--- Draws the healthbars above enemies straight into the HUD's gui: each record's bar, texts and status slots.
-- HealthbarsRecords.lua decides what a record shows, HealthbarsLayout.lua fills its slots, and HealthbarsRuntime.lua
-- calls Draw.draw once per frame. Places, sizes and colours follow UIWidget's and UIRenderer's arithmetic step by step,
-- so keep the order of the additions and the 1-px floors.
-- The game runs Lua without the JIT compiler: a frame must make no table, closure or string, and every call counts.

local Draw = {}

local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local math_sqrt = math.sqrt

--- The layers of a bar's parts, from the bar's own layer up.
local LAYER_BACKGROUND = 0
local LAYER_GHOST = 2
local LAYER_FILL = 3
local LAYER_SHIELD = 5
local LAYER_CAP = 4

--- The layers with the nearest bar on top (draw_nearest): all bars in a lower band, all texts and slots in an upper one.
-- A record gets BAR_LAYERS in the first and up to TOP_LAYERS in the second, which must end below HUD_PANELS, where the
-- HUD's panels start. PLACES records still get the 4 layers each that a slot needs; any more share the lowest place.
local BAR_LAYERS = 6
local TOP_LAYERS = 12
local PLACES = 29
local HUD_PANELS = 301

--- Slots of the pass colours and of the colours shared per frame.
local BACKGROUND = 1
local GHOST = 2
local FILL = 3
local SHIELD = 4
local CAP = 5

--- The texts' box in UI units, which Draw.new takes from the template.
local T_W = 0
local T_H = 0

--- The kinds of text: damage numbers of normal, weakspot and critical hits, the DPS report and the info label.
local NORMAL = 1
local WEAKSPOT = 2
local CRITICAL = 3
local REPORT = 4
local LABEL = 5

--- Units the info label and the rows above it go up per 100 % of label size, so the letters' feet stay put (measured).
local RISE = 13.5

--- The frame's values, set by Draw.begin_frame. Upvalues, as reading a field of the state costs more.
-- Draw a frame's bars right after its begin_frame and never mix two states. Vector3 values don't outlast their frame,
-- so begin_frame drops the shared sizes.
local f_gui = false
local f_options = false
local f_flags = 0
local f_P = 1
local f_inv = 1
local f_A0 = 1
local f_I = 1
local f_start_layer = false
local f_Vector3 = false
local f_Gui2_rect = false
local f_Gui2_bitmap = false
local f_Color_create = false
local f_colors = false
local f_shared = false
local f_full_w = 0
local f_bar_h = 0
local f_shield_h = 0
local f_size_full = false
local f_size_shield_full = false
local f_size_cap = false
local f_W = 0
local f_bar_y = 0
local f_shield_y = 0
local f_shield_offset_y = 0
local f_cap_w = 0
local f_cap_h = 0
local f_cap_y = 0
local f_cap_material = false

--- The texts' values. f_sl is the start layer, 0 without one. f_n_texts doesn't count the DPS reports, f_n_dps does.
local f_slug_text = false
local f_font = false
local f_t_opts = false
local f_sl = 0
local f_box = false
local f_white = false
local f_yellow = false
local f_orange = false
local f_report = false
local f_label = false
local f_rise = 0
local f_box_w = 0
local f_pool = false
local f_num_drop = false
local f_n_texts = 0
local f_n_dps = 0

--- The status slots' values. Without a font (f_gfont is false) only their icons are drawn.
local f_gfont = false
local f_g_rb = false
local f_g_cc = false
local f_gsize = false

--- The look of the slots' numbers (Layout.OUTLINE: 0 plain, 1 soft shadow, 2 dark edge), and the shadow's texture.
local f_outline = 0
local f_soft = false

--- The HUD's time and Layout.pulse, for the icons of effects about to end.
local f_now = 0
local f_pulse = false

--- The box of a slot's wide text, made on first use. make_gsize empties it, which runs before any slot text of a frame.
local f_gwide = false

--- Makes the drawing state from the template's look and the engine's functions.
-- deps.span holds the width of the bars without their own. Without deps.status_text_options no slots are drawn.
-- tab: deps template, engine functions, number pool and knobs (see HealthbarsRuntime.lua's build)
-- treturn: tab state for the other functions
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
	local text_style = template.get_text_style()
	local text_offset = text_style.offset
	local dns = template.damage_number_settings
	local named_color = template.named_color
	local Numbers = deps.Numbers
	-- render_pass is set and taken out again, so that no frame has to grow the table
	local options = {
		color = false,
		snap_pixel_positions = false,
		render_pass = false,
	}

	options.render_pass = nil

	local t_opts = {
		material_flags = 0,
		flags = 0,
		color = false,
		render_pass = false,
		snap_pixel_positions = false,
	}

	t_opts.render_pass = nil

	T_W = text_style.size[1]
	T_H = text_style.size[2]

	local default_color = named_color(dns.default_color)

	-- texts(), numbers() and scale_texts() hold these as literals, which cost less than upvalues
	assert(text_offset[1] == -W * 0.5 and text_offset[2] == -6 and text_offset[3] == 2 and (0 - T_H) / 2 == -3
		and dns.x_offset == 1 and dns.y_offset == 15 and dns.x_offset_between_numbers == 38
		and Numbers.DURATION == 3 and Numbers.EXPAND == 0.2 and Numbers.SHRINK_START == 2 and Numbers.SHRINK == 1
		and Numbers.BONUS == 30 and Numbers.FIRST_SCALE == 1.2 and Numbers.CRIT_SCALE == 1.5
		and default_color[1] == 255 and dns.dps_y_offset == -24 and dns.has_taken_damage_timer_y_offset == 34,
		"HealthbarsDraw: the template's text settings differ from texts()'s and scale_texts()'s literals")

	local status_text_options = deps.status_text_options
	local g_opts_rb, g_opts_cc = false, false
	local g_edge_rb, g_edge_cc, g_layout = false, false, false

	if status_text_options then
		local _, Layout = template.get_status()

		-- grid_slots(), icon_edge(), soft_shadow() and the boxes hold these as literals
		assert(Layout.ICON_SIZE == 25 and Layout.TEXT_WIDE == 29 and Layout.ICON_Z == 10 and Layout.TEXT_Z == 11 and
			Layout.EDGE_Z == 9 and 25 * Layout.EDGE_SHARE == 0.75 and Layout.SOFT_ALPHA == 255 and
			Layout.SOFT_CHAR == 0.6 and Layout.SOFT_HEIGHT == 0.72 and Layout.SOFT_PAD == 14 and Layout.SOFT_SIZE == 1.4 and
			Layout.SOFT_RISE == 0.66,
			"HealthbarsDraw: the status slots' size or layers differ from grid_slots()'s literals")

		--- Returns the options of a slot's text for an alignment, with the keys that a frame sets.
		-- string: horizontal horizontal alignment
		-- string: vertical vertical alignment
		-- treturn: tab
		local function options_for(horizontal, vertical)
			local o, pass_style = status_text_options(horizontal, vertical)

			-- The draw does nothing for these options of the game's text pass
			assert(pass_style.material == nil and pass_style.text_fit_with == nil and pass_style.box_color == nil and
				pass_style.debug_draw_box == false, "HealthbarsDraw: the status text style takes an optional branch")
			o.material_flags = 0
			o.flags = 0
			o.color = false
			o.render_pass = false
			o.snap_pixel_positions = false
			o.render_pass = nil

			return o
		end

		g_opts_rb = options_for("right", "bottom")
		g_opts_cc = options_for("center", "center")
		-- Without a drop shadow, for numbers with a dark edge
		g_edge_rb = options_for("right", "bottom")
		g_edge_cc = options_for("center", "center")
		g_edge_rb.shadow = false
		g_edge_cc.shadow = false
		g_layout = Layout
	end

	return {
		Gui2_rect = deps.Gui2_rect,
		Gui2_bitmap = deps.Gui2_bitmap,
		Gui2_slug_text = deps.Gui2_slug_text or false,
		Gui_RenderPass = deps.Gui_RenderPass or 0,
		Numbers = Numbers,
		num_pool = deps.num_pool or false,
		Color_create = deps.Color_create,
		Vector3 = deps.Vector3,
		Vector3_to_elements = deps.Vector3_to_elements,
		Unit_world_position = deps.Unit_world_position,
		Unit_has_node = deps.Unit_has_node,
		Unit_node = deps.Unit_node,
		Camera_local_position = deps.Camera_local_position,
		Camera_local_rotation = deps.Camera_local_rotation,
		Quaternion_forward = deps.Quaternion_forward,
		Camera_near_range = deps.Camera_near_range,
		Camera_inside_frustum = deps.Camera_inside_frustum,
		Camera_world_to_screen = deps.Camera_world_to_screen,
		dev = deps.dev or false,
		n_frustum_checks = 0,
		n_frustum_mismatches = 0,
		n_frustum_draw_only = 0,
		n_frustum_engine_only_screen = 0,
		n_frustum_engine_only_near = 0,
		RENDER_PASS_LAYER = deps.RENDER_PASS_LAYER,
		bor = deps.bor,
		resolution = deps.resolution,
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
		-- The bar's parts in UI units, centred on the pivot's height; the shield line sits 2 above the fill's middle
		span = deps.span or { W = W },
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
		font_path = false,
		font_flags = 0,
		t_opts = t_opts,
		-- By kind of text: the template's colours and fonts, then the player's settings (Draw.set_texts)
		base_colors = { default_color, named_color(dns.weakspot_color), named_color(dns.crit_color), text_style.text_color,
			text_style.text_color },
		base_fs = { dns.default_font_size, dns.default_font_size, dns.default_font_size, dns.dps_font_size,
			dns.dps_font_size },
		base_fs_hundreds = dns.hundreds_font_size,
		texts = { colors = {}, sizes = { 1, 1, 1, 1, 1 }, pop = false, report_below = false },
		-- What scale_texts makes of them, by kind: [1] to [3] RGB, [4] the frame's shared Color or false, [5] alpha from
		-- 0 to 1, [6] font size. Then for damage numbers [7] the font size from 100 on, [8] the expand bonus and [9] the
		-- step to the next one, and for the report and the label [7] their distance from the numbers.
		text_slots = { { 0, 0, 0, false, 1, 0, 0, 0, 0 }, { 0, 0, 0, false, 1, 0, 0, 0, 0 }, { 0, 0, 0, false, 1, 0, 0, 0, 0 },
			{ 0, 0, 0, false, 1, 0, 0 }, { 0, 0, 0, false, 1, 0, 0 } },
		text_I = false,
		text_RS = false,
		text_P = false,
		text_rise = 0,
		text_box_w = T_W,
		g_opts_rb = g_opts_rb,
		g_opts_cc = g_opts_cc,
		g_edge_rb = g_edge_rb,
		g_edge_cc = g_edge_cc,
		g_layout = g_layout,
		soft_shadow_material = template.soft_shadow_material or false,
		gui = false,
		P = 1,
		inv = 1,
		A0 = 1,
		I = 1,
		flags = 0,
		start_layer = false,
		-- The HUD's time, which HealthbarsRuntime.lua sets before each draw
		now = 0,
		options = options,
		render_pass = false,
		render_pass_hdr = false,
		full_w = 0,
		bar_h = 0,
		shield_h = 0,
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
		-- Whether the nearest of overlapping records lies on top; HealthbarsRuntime.lua sets it before each draw
		nearest = false,
		-- For draw_nearest: the frame's drawn records, and the same from the nearest on, kept for the next frame's sort
		drawn = deps.new_array(128),
		order = deps.new_array(128),
		n_order = 0,
		-- The last frame's counts; n_nc_view is the numbered candidates in view
		n_drawn = 0,
		n_bars = 0,
		n_texts = 0,
		n_dps = 0,
		n_nc_view = 0,
		n_grid_records = 0,
		n_grid_icons = 0,
		n_grid_texts = 0,
		n_grid_glyphs = 0,
	}
end

--- Takes the texts' font. Without it no text is drawn.
-- The path array is kept, as the game refills it in place when the language changes.
-- tab: st drawing state
-- ?tab: font_data font manager's data for the text style's font
function Draw.attach_text(st, font_data)
	st.font_path = font_data and font_data.path or false
	st.font_flags = font_data and font_data.render_flags or 0
end

--- Takes the texts' settings, which the next frame with texts applies (scale_texts).
-- `colors` (ARGB, false for the template's) and `sizes` (1 = the template's) are by kind of text. `pop` is the expand
-- bonus in units, false for the template's 30 px. `report_below`: a DPS report can stand below damage numbers.
-- tab: st drawing state
-- tab: texts settings (HealthbarsRecords.lua's cfg.texts)
function Draw.set_texts(st, texts)
	st.texts = texts
	st.text_I = false
end

--- Returns the room a text needs, as a share of what it needs at size 1.
-- It is 1 at size 1 for every HUD scale, so the template's sizes keep the template's places.
-- number: s text's size
-- number: r resolution scale, which the fonts follow, over the HUD scale, which the places follow
-- treturn: number
local function room(s, r)
	if s < 1 then
		return math_min(1, s * r)
	end

	return 1 + (s - 1) * r
end

--- Fills the texts' slots from the template and the settings, after a change of the settings, intensity or a scale.
-- tab: st drawing state
-- number: I colour intensity
-- number: RS resolution scale
-- number: P HUD scale
local function scale_texts(st, I, RS, P)
	local slots, texts = st.text_slots, st.texts
	local colors, sizes, pop = texts.colors, texts.sizes, texts.pop and texts.pop * RS or 30
	local r = RS / P
	-- A merged number changes between a normal and a weakspot hit with every hit, so both have one step.
	local plain, critical = math_max(sizes[NORMAL], sizes[WEAKSPOT]), sizes[CRITICAL]

	for i = NORMAL, LABEL do
		local c, slot, s = colors[i] or st.base_colors[i], slots[i], sizes[i]

		slot[1], slot[2], slot[3] = c[2] * I, c[3] * I, c[4] * I
		slot[5] = c[1] / 255
		slot[6] = st.base_fs[i] * s * RS

		if i <= CRITICAL then
			slot[7] = st.base_fs_hundreds * s * RS
			-- A size above 1 adds nothing to the bonus.
			slot[8] = pop * math_min(s, 1)
			slot[9] = 38 * room(i == CRITICAL and critical or plain, r)
		end
	end

	-- 0.8 is 1.2 / 1.5: the newest number is drawn at 1.5 times its size when critical, else at 1.2 times
	slots[REPORT][7] = 24 * (texts.report_below and room(math_max(critical, 0.8 * plain), r) or 1)
	st.text_rise = RISE * (room(sizes[LABEL], r) - 1)
	slots[LABEL][7] = 34 + st.text_rise
	-- A text breaks into two lines at the box's end.
	st.text_box_w = T_W * math_max(1, plain, critical, sizes[REPORT], sizes[LABEL])
	st.text_I, st.text_RS, st.text_P = I, RS, P
end

--- The status slots' part of Draw.begin_frame, on its own as LuaJIT allows a function only 60 upvalues.
-- tab: st drawing state
-- int: text_flags texts' material flags
-- int: font_flags font's render flags
-- ?string: render_pass base render pass
-- bool: snap whether texts snap to whole pixels
local function begin_grid(st, text_flags, font_flags, render_pass, snap)
	local outline = st.g_layout.OUTLINE
	local o, centred = st.g_opts_rb, st.g_opts_cc

	if outline == 2 then
		o, centred = st.g_edge_rb, st.g_edge_cc
	elseif outline == 1 then
		-- No shadow while its texture is not loaded.
		f_soft = st.soft_shadow_material and st.soft_shadow_material() or false

		if not f_soft then
			outline = 0
		end
	end

	f_outline = outline
	f_now, f_pulse = st.now, st.g_layout.pulse
	o.material_flags = text_flags
	o.flags = font_flags
	o.render_pass = render_pass
	o.snap_pixel_positions = snap
	f_g_rb = o
	o = centred
	o.material_flags = text_flags
	o.flags = font_flags
	o.render_pass = render_pass
	o.snap_pixel_positions = snap
	f_g_cc = o
	f_gfont = st.font_path
end

--- Takes the frame's values from the renderer and the render settings, the way UIRenderer reads them.
-- tab: st drawing state
-- tab: ui_renderer HUD's renderer
-- tab: render_settings HUD's render settings
-- ?bool: text whether texts are drawn
-- ?bool: grid whether status slots are drawn
function Draw.begin_frame(st, ui_renderer, render_settings, text, grid)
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

	-- UIRenderer's default is off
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
	local W = st.span.W
	local full_w = W * P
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

	f_gui = st.gui
	f_options = options
	f_flags = flags
	f_P = P
	f_inv = st.inv
	f_A0 = st.A0
	f_I = st.I
	f_start_layer = st.start_layer
	f_Vector3 = st.Vector3
	f_Gui2_rect = st.Gui2_rect
	f_Gui2_bitmap = st.Gui2_bitmap
	f_Color_create = st.Color_create
	f_colors = st.colors
	f_shared = shared
	f_full_w = st.full_w
	f_bar_h = st.bar_h
	f_shield_h = st.shield_h
	f_size_full = false
	f_size_shield_full = false
	f_size_cap = false
	f_W = W
	f_bar_y = st.bar_y
	f_shield_y = st.shield_y
	f_shield_offset_y = st.shield_offset_y
	f_cap_w = st.cap_w
	f_cap_h = st.cap_h
	f_cap_y = st.cap_y
	f_cap_material = st.cap_material

	if text or grid then
		-- The keys of UIRenderer.script_draw_text, whose render pass never gets "_hdr"
		local bor = st.bor
		local text_flags = bor(0, render_settings.material_flags or 0)
		local font_flags = st.font_flags
		local text_snap = options.snap_pixel_positions

		if ui_renderer.render_pass_flag then
			text_flags = bor(text_flags, st.RENDER_PASS_LAYER)
			font_flags = font_flags + st.Gui_RenderPass
		end

		f_slug_text = st.Gui2_slug_text

		if text then
			local t_opts = st.t_opts
			local RS = resolution.scale
			local I = st.I
			local slots = st.text_slots

			t_opts.material_flags = text_flags
			t_opts.flags = font_flags
			t_opts.render_pass = render_pass
			t_opts.snap_pixel_positions = text_snap

			if I ~= st.text_I or RS ~= st.text_RS or P ~= st.text_P then
				scale_texts(st, I, RS, P)
			end

			for i = NORMAL, LABEL do
				slots[i][4] = false
			end

			f_font = st.font_path
			f_t_opts = t_opts
			f_sl = st.start_layer or 0
			f_box = false
			f_white = slots[NORMAL]
			f_yellow = slots[WEAKSPOT]
			f_orange = slots[CRITICAL]
			f_report = slots[REPORT]
			f_label = slots[LABEL]
			f_rise = st.text_rise
			f_box_w = st.text_box_w
			f_pool = st.num_pool
			f_num_drop = st.Numbers.drop
		else
			-- No label is drawn (no font yet): its row keeps the template's height.
			f_rise = 0
		end

		if grid then
			begin_grid(st, text_flags, font_flags, render_pass, text_snap)
		end
	end

	f_n_texts = 0
	f_n_dps = 0
	f_gsize = false
end

--- Lets go of a destroyed HUD's gui, camera position and engine values, also in the upvalues.
-- tab: st drawing state
function Draw.detach(st)
	st.gui = false
	st.camera_position = false

	local drawn, order = st.drawn, st.order

	for i = 1, st.n_order do
		drawn[i], order[i] = false, false
	end

	st.n_order = 0

	local o = st.g_opts_rb

	if o then
		o.color = false
		st.g_opts_cc.color = false
		st.g_edge_rb.color = false
		st.g_edge_cc.color = false
	end

	f_gfont = false
	f_g_rb = false
	f_g_cc = false
	f_gsize = false
	f_gwide = false
	f_gui = false
	f_options = false
	f_shared = false
	f_size_full = false
	f_size_shield_full = false
	f_size_cap = false
	f_font = false
	f_t_opts = false
	f_box = false
	f_white = false
	f_yellow = false
	f_orange = false
	f_report = false
	f_label = false
	f_pool = false
end

--- Returns the colour of a bar's part. At the frame's own alpha it is made once per frame.
-- int: i part, BACKGROUND to CAP
-- number: A alpha
-- treturn: param Color
local function color_of(i, A)
	local c = f_colors[i]
	local I = f_I

	if A == f_A0 then
		local color = f_shared[i]

		if not color then
			color = f_Color_create(c[1] * A, c[2] * I, c[3] * I, c[4] * I)
			f_shared[i] = color
		end

		return color
	end

	return f_Color_create(c[1] * A, c[2] * I, c[3] * I, c[4] * I)
end

--- Draws a rect. The place and the width are in UI units, the height in pixels.
-- number: x left edge
-- number: y top edge
-- number: z layer without the start layer
-- number: w width
-- number: h_px height in pixels
-- param: color Color
-- param: size shared size as a Vector3, false to make one from w and h_px
local function rect(x, y, z, w, h_px, color, size)
	local P = f_P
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

		size = f_Vector3(pw, h_px, 0)
	end

	local start_layer = f_start_layer

	if start_layer then
		z = start_layer + z
	end

	f_options.color = color
	f_Gui2_rect(f_gui, f_Vector3(px, py, z), size, f_options)
end

--- Draws a record's bar: background, ghost, fill, shield line and end cap.
-- tab: st drawing state
-- tab: e record
-- number: xb pivot's x in UI units
-- number: yb pivot's y in UI units
-- number: z bar's layer
-- number: A alpha, above 0
-- treturn: bool whether the record shows its bar
local function bar(st, e, xb, yb, z, A)
	if not e.bar_on then
		return false
	end

	local P = f_P
	local bar_y = yb + f_bar_y
	local bar_h = f_bar_h
	local start_layer = f_start_layer
	-- The fill and the end cap, which every bar has, have rect() and color_of() written out to save the calls
	local own_alpha = A == f_A0
	local I = f_I
	local w_b = e.w_b

	if w_b > 0 then
		rect(xb + e.off_b, bar_y, z + LAYER_BACKGROUND, w_b, bar_h, color_of(BACKGROUND, A), false)
	end

	local w_g = e.w_g

	if w_g > 0 then
		rect(xb + e.off_g, bar_y, z + LAYER_GHOST, w_g, bar_h, color_of(GHOST, A), false)
	end

	local fill_x = xb + e.fill_x
	local w_h = e.w_h

	if w_h > 0 then
		local size = false

		if w_h == f_W then
			size = f_size_full

			if not size then
				size = f_Vector3(f_full_w, bar_h, 0)
				f_size_full = size
				st.size_full = size
			end
		end

		local color = own_alpha and f_shared[FILL]

		if not color then
			local c = f_colors[FILL]

			color = f_Color_create(c[1] * A, c[2] * I, c[3] * I, c[4] * I)

			if own_alpha then
				f_shared[FILL] = color
			end
		end

		local px = fill_x * P
		local py = bar_y * P

		if px < 1 and fill_x > 0 then
			px = 1
		end

		if py < 1 and bar_y > 0 then
			py = 1
		end

		if not size then
			local pw = w_h * P

			if pw < 1 then
				pw = 1
			end

			size = f_Vector3(pw, bar_h, 0)
		end

		local fill_z = z + LAYER_FILL

		if start_layer then
			fill_z = start_layer + fill_z
		end

		f_options.color = color
		f_Gui2_rect(f_gui, f_Vector3(px, py, fill_z), size, f_options)
	end

	local w_s = e.w_s

	if w_s > 0 then
		local size = false

		if w_s == f_W then
			size = f_size_shield_full

			if not size then
				size = f_Vector3(f_full_w, f_shield_h, 0)
				f_size_shield_full = size
				st.size_shield_full = size
			end
		end

		rect(fill_x, yb + f_shield_y + f_shield_offset_y, z + LAYER_SHIELD, w_s, f_shield_h, color_of(SHIELD, A), size)
	end

	local x = xb - f_cap_w + e.off_cap
	local y = yb + f_cap_y
	local px = x * P
	local py = y * P

	if px < 1 and x > 0 then
		px = 1
	end

	if py < 1 and y > 0 then
		py = 1
	end

	local size_cap = f_size_cap

	if not size_cap then
		local cw = f_cap_w * P
		local ch = f_cap_h * P

		size_cap = f_Vector3(cw < 1 and 1 or cw, ch < 1 and 1 or ch, 0)
		f_size_cap = size_cap
		st.size_cap = size_cap
	end

	local cap_z = z + LAYER_CAP

	if start_layer then
		cap_z = start_layer + cap_z
	end

	local color = own_alpha and f_shared[CAP]

	if not color then
		local c = f_colors[CAP]

		color = f_Color_create(c[1] * A, c[2] * I, c[3] * I, c[4] * I)

		if own_alpha then
			f_shared[CAP] = color
		end
	end

	local options = f_options

	options.color = color
	f_Gui2_bitmap(f_gui, f_cap_material, f_flags, f_Vector3(px, py, cap_z), size_cap, options)

	return true
end

Draw.bar = bar

--- Makes the frame's text box in pixels, on its first text.
-- treturn: param Vector3
local function make_box()
	local P = f_P
	local bw = f_box_w * P
	local bh = T_H * P
	local box = f_Vector3(bw < 1 and 1 or bw, bh < 1 and 1 or bh, 0)

	f_box = box

	return box
end

--- Makes the colour that a kind's texts share at the frame's own alpha, on its first text.
-- tab: slot kind's slot (scale_texts)
-- number: A frame's own alpha
-- treturn: param Color
local function shared_color(slot, A)
	local color = f_Color_create(255 * slot[5] * A, slot[1], slot[2], slot[3])

	slot[4] = color

	return color
end

--- Advances the timers of damage numbers that are in view but not drawn, by the same rules as texts().
-- tab: e record or numbered candidate
-- number: dt frame's time step
local function numbers(e, dt)
	local node = e.num_head
	local prev = false

	while node do
		local older = node.next
		local time = node.time

		if node.crit then
			node.expanding = true
		end

		if node.expanding then
			local etime = node.etime

			if etime >= 0.2 then
				node.expanding = false
				node.shrink = 2
			else
				node.etime = etime + dt
			end
		end

		if time >= 3 then
			f_num_drop(f_pool, e, prev, node)
		else
			node.time = time + dt
			prev = node
		end

		node = older
	end
end

--- Draws a record's damage numbers, newest first, then its DPS report and info label, and advances the numbers.
-- An expired number is taken out but drawn once more, a shrinking one also fades every older one, and a critical one
-- never shrinks. The report stands below the numbers and the label above. One long function, as every call costs time.
-- tab: e record
-- number: xb pivot's x in UI units
-- number: yb pivot's y in UI units
-- number: z record's layer
-- number: A alpha, above 0
-- number: dt frame's time step
local function texts(e, xb, yb, z, A, dt)
	-- Keep the additions apart, as (y - 3) - 6 is not always y - 9 in floating point
	local x0 = (xb + e.fill_x) + 1
	local y0 = ((yb + -3) + -6) + 15
	local P = f_P
	local px0 = x0 * P

	if px0 < 1 and x0 > 0 then
		px0 = 1
	end

	local z0 = z + 2
	local zs = f_sl + z0
	local box = f_box
	local node = e.num_head

	if node then
		local A0 = f_A0
		local options = f_t_opts
		local py = y0 * P

		if py < 1 and y0 > 0 then
			py = 1
		end

		local older = node.next
		local time = node.time
		local prev = false
		local ta = 255

		if time >= 3 then
			f_num_drop(f_pool, e, false, node)
		else
			time = time + dt
			node.time = time
			prev = node
		end

		local slot = f_white
		local crit = node.crit

		if crit then
			slot = f_orange
			node.expanding = true
		elseif node.ws then
			slot = f_yellow
		end

		local value = node.value
		local font_size = slot[6]

		if not (value <= 99) then
			font_size = slot[7]
		end

		if crit or node.expanding then
			local etime = node.etime

			if etime >= 0.2 then
				node.expanding = false
				node.shrink = 2
			else
				local progress = etime / 0.2

				if progress < 0 then
					progress = 0
				end

				font_size = font_size + slot[8] * (1 - progress)
				node.etime = etime + dt
			end
		else
			local shrink = node.shrink

			if shrink >= 0 and shrink < time then
				local s = 1 - (time - shrink)

				font_size = font_size * s
				ta = ta * s
			end
		end

		local color = slot[4]

		if ta ~= 255 or A ~= A0 then
			color = f_Color_create(ta * slot[5] * A, slot[1], slot[2], slot[3])
		elseif not color then
			color = shared_color(slot, A)
		end

		if crit then
			font_size = font_size * 1.5
		else
			font_size = font_size * 1.2
		end

		if not box then
			box = make_box()
		end

		options.color = color
		f_slug_text(f_gui, value, f_font, font_size, f_Vector3(px0, py, zs), box, options)

		node = older

		if node then
			local o = 1
			local off = slot[9]

			repeat
				older = node.next
				time = node.time

				if time >= 3 then
					f_num_drop(f_pool, e, prev, node)
				else
					time = time + dt
					node.time = time
					prev = node
				end

				slot = f_white
				crit = node.crit

				if crit then
					slot = f_orange
					node.expanding = true
				elseif node.ws then
					slot = f_yellow
				end

				value = node.value
				font_size = slot[6]

				if not (value <= 99) then
					font_size = slot[7]
				end

				if crit or node.expanding then
					local etime = node.etime

					if etime >= 0.2 then
						node.expanding = false
						node.shrink = 2
					else
						local progress = etime / 0.2

						if progress < 0 then
							progress = 0
						end

						font_size = font_size + slot[8] * (1 - progress)
						node.etime = etime + dt
					end
				else
					local shrink = node.shrink

					if shrink >= 0 and shrink < time then
						local s = 1 - (time - shrink)

						font_size = font_size * s
						ta = ta * s
					end
				end

				color = slot[4]

				if ta ~= 255 or A ~= A0 then
					color = f_Color_create(ta * slot[5] * A, slot[1], slot[2], slot[3])
				elseif not color then
					color = shared_color(slot, A)
				end

				local x = x0 + off
				local px = x * P

				if px < 1 and x > 0 then
					px = 1
				end

				options.color = color
				f_slug_text(f_gui, value, f_font, font_size, f_Vector3(px, py, f_sl + (z0 + o)), box, options)
				o = o + 1
				off = off + slot[9]
				node = older
			until not node

			f_n_texts = f_n_texts + o
		else
			f_n_texts = f_n_texts + 1
		end
	end

	local dps_text = e.dps_text

	if dps_text then
		local slot = f_report
		local color = slot[4]

		if A ~= f_A0 then
			color = f_Color_create(255 * slot[5] * A, slot[1], slot[2], slot[3])
		elseif not color then
			color = shared_color(slot, A)
		end

		local y = y0 + slot[7]
		local py = y * P

		if py < 1 and y > 0 then
			py = 1
		end

		if not box then
			box = make_box()
		end

		local options = f_t_opts

		options.color = color
		f_slug_text(f_gui, dps_text, f_font, slot[6], f_Vector3(px0, py, zs), box, options)
		f_n_dps = f_n_dps + 1
	end

	local label = e.label

	if label then
		local slot = f_label
		local color = slot[4]

		if A ~= f_A0 then
			color = f_Color_create(255 * slot[5] * A, slot[1], slot[2], slot[3])
		elseif not color then
			color = shared_color(slot, A)
		end

		local y = y0 - slot[7]
		local py = y * P

		if py < 1 and y > 0 then
			py = 1
		end

		if not box then
			box = make_box()
		end

		local options = f_t_opts

		options.color = color
		f_slug_text(f_gui, label, f_font, slot[6], f_Vector3(px0, py, zs), box, options)
		f_n_texts = f_n_texts + 1
	end
end

Draw.texts = texts

--- Makes the frame's slot size in pixels, on its first slot, and drops the last frame's wide box.
-- treturn: param Vector3
local function make_gsize()
	local s = 25 * f_P
	local size

	if s < 1 then
		size = f_Vector3(1, 1, 0)
	else
		size = f_Vector3(s, s, 0)
	end

	f_gsize = size
	f_gwide = false

	return size
end

--- Makes the frame's box for slot texts that need more than the slot's width, on the first such text.
-- treturn: param Vector3
local function make_gwide()
	local w = 29 * f_P
	local h = 25 * f_P

	if w < 1 then
		w = 1
	end

	if h < 1 then
		h = 1
	end

	local size = f_Vector3(w, h, 0)

	f_gwide = size

	return size
end

--- Draws an icon's dark edge: four black copies, each 0.75 units but at least 0.75 px towards a corner.
-- They overlap, so they take the square of the icon's alpha. Otherwise the edge would stay dark while the bar fades.
-- string: mat icon's material
-- number: a icon's alpha, 0 to 255
-- number: px icon's x in pixels
-- number: py icon's y in pixels
-- number: z layer below the icon's
-- param: size icon's size as a Vector3
local function icon_edge(mat, a, px, py, z, size)
	local d = 0.75 * f_P
	local gui, flags, options, bitmap, vector = f_gui, f_flags, f_options, f_Gui2_bitmap, f_Vector3

	if d < 0.75 then
		d = 0.75
	end

	options.color = f_Color_create(a * a / 255, 0, 0, 0)
	bitmap(gui, mat, flags, vector(px - d, py - d, z), size, options)
	bitmap(gui, mat, flags, vector(px + d, py - d, z), size, options)
	bitmap(gui, mat, flags, vector(px - d, py + d, z), size, options)
	bitmap(gui, mat, flags, vector(px + d, py + d, z), size, options)
end

--- Draws the soft shadow behind a slot's number, from the number's estimated size (Layout.SOFT_CHAR and so on).
-- string: txt number
-- number: fs font size in pixels
-- number: right right edge of the number's box in pixels
-- number: w width of the box in pixels
-- number: py top of the box in pixels
-- number: z layer between the icon and the number
-- bool: centred whether the number is centred in its box
-- param: shade Color
local function soft_shadow(txt, fs, right, w, py, z, centred, shade)
	local P = f_P
	local text_w = 0.6 * fs * #txt
	local pad = 14 * P
	local box_w = 1.4 * (text_w + pad)
	local box_h = 1.4 * (0.72 * fs + pad)
	local options = f_options
	local x, y

	if centred then
		x = right - w * 0.5
		y = py + 12.5 * P
	else
		x = right - text_w * 0.5
		y = py + 25 * P - 0.66 * fs
	end

	options.color = shade
	f_Gui2_bitmap(f_gui, f_soft, f_flags, f_Vector3(x - box_w * 0.5, y - box_h * 0.5, z), f_Vector3(box_w, box_h, 0), options)
end

--- Draws the dark edge around a slot's number: four copies of it, moved as icon_edge's.
-- By far the dearest thing a slot draws, as a text costs the engine about ten times an icon.
-- string: txt number
-- tab: font font's path array
-- number: fs font size in pixels
-- number: px left edge of the number's box in pixels
-- number: py top of the box in pixels
-- number: z layer between the icon and the number
-- param: box number's box as a Vector3
-- tab: options number's text options
-- param: shade Color
local function number_edge(txt, font, fs, px, py, z, box, options, shade)
	local d = 0.75 * f_P
	local gui, slug_text, vector = f_gui, f_slug_text, f_Vector3

	if d < 0.75 then
		d = 0.75
	end

	options.color = shade
	slug_text(gui, txt, font, fs, vector(px - d, py - d, z), box, options)
	slug_text(gui, txt, font, fs, vector(px + d, py - d, z), box, options)
	slug_text(gui, txt, font, fs, vector(px - d, py + d, z), box, options)
	slug_text(gui, txt, font, fs, vector(px + d, py + d, z), box, options)
end

--- Draws a record's status slots in slot order, each its icon and then its text.
-- With Outlined numbers on, a shadow or an edge goes between icon and text, and the icons one layer down for it.
-- The icon of an effect about to end pulses, but not on a dying enemy, whose effects nobody renews.
-- tab: e record
-- number: xb pivot's x in UI units
-- number: yb pivot's y in UI units
-- number: z record's layer
-- number: A alpha, above 0
local function grid_slots(e, xb, yb, z, A)
	local cache = e.grid
	local slots = cache.slots
	local P, I = f_P, f_I
	local xc = xb + -12.5
	local yc = yb + -12.5
	local zi = z + 10
	local zt = z + 11
	local sl = f_start_layer
	local font = f_gfont
	local size = f_gsize
	local edge = cache.edge
	local outline = f_outline
	local shade = false

	-- The rows above the info label go up as it grows (scale_texts).
	if e.g_row then
		yc = yc - f_rise
	end

	if outline ~= 0 then
		zi = z + 9
	end

	if sl then
		zi = sl + zi
		zt = sl + zt
	end

	if not size then
		size = make_gsize()
	end

	for j = 1, e.g_n do
		local s = slots[j]
		local x = xc + s.x
		local y = yc + s.y
		local px = x * P
		local py = y * P

		if px < 1 and x > 0 then
			px = 1
		end

		if py < 1 and y > 0 then
			py = 1
		end

		local mat = s.mat

		if mat then
			local options = f_options
			local warn = s.warn
			local light = I

			if j == edge then
				icon_edge(mat, s.ia * A, px, py, zi - 1, size)
			end

			if warn and not e.dying then
				light = I * f_pulse(f_now - warn)
			end

			options.color = f_Color_create(s.ia * A, s.ir * light, s.ig * light, s.ib * light)
			f_Gui2_bitmap(f_gui, mat, f_flags, f_Vector3(px, py, zi), size, options)
		end

		local txt = s.txt

		if txt and font then
			local fs = s.fs * P
			local o = f_g_rb
			local wx = s.wx
			local box = size

			if fs < 1 then
				fs = 1
			end

			if s.cen then
				o = f_g_cc
			end

			if wx then
				x = xb + -14.5 + wx
				px = x * P

				if px < 1 and x > 0 then
					px = 1
				end

				box = f_gwide or make_gwide()
			end

			if outline ~= 0 then
				if outline == 1 then
					shade = shade or f_Color_create(255 * A, 0, 0, 0)

					local w = (wx and 29 or 25) * P

					soft_shadow(txt, fs, px + w, w, py, zt - 1, s.cen, shade)
				else
					shade = shade or f_Color_create(255 * A * A, 0, 0, 0)
					number_edge(txt, font, fs, px, py, zt - 1, box, o, shade)
				end
			end

			o.color = f_Color_create(s.ta * A, s.tr * I, s.tg * I, s.tb * I)
			f_slug_text(f_gui, txt, font, fs, f_Vector3(px, py, zt), box, o)
		end
	end
end

Draw.grid_slots = grid_slots

--- Counts where the draw's own test for being in view and Camera.inside_frustum disagree (the frustum_check knob).
-- tab: st drawing state
-- param: camera HUD's camera
-- param: anchor bar's world position as a Vector3
-- bool: in_view draw's own answer
-- bool: by_depth whether the draw's depth test already said no, before the one on the screen
local function check_frustum(st, camera, anchor, in_view, by_depth)
	st.n_frustum_checks = st.n_frustum_checks + 1

	if st.Camera_inside_frustum(camera, anchor) > 0 then
		if in_view then
			return
		elseif by_depth then
			st.n_frustum_engine_only_near = st.n_frustum_engine_only_near + 1
		else
			st.n_frustum_engine_only_screen = st.n_frustum_engine_only_screen + 1
		end
	elseif in_view then
		st.n_frustum_draw_only = st.n_frustum_draw_only + 1
	else
		return
	end

	st.n_frustum_mismatches = st.n_frustum_mismatches + 1
end

--- Sorts the frame's records from the nearest on and gives each its place: the number of records it lies on.
-- It starts from the last frame's order, which rarely changes. Records are pooled, so one in that list may stand for
-- another enemy now, and only those drawn in this frame stay.
-- Don't add a distance margin: in a crowd it would leave clearly farther records on top.
-- tab: st drawing state
-- int: m number of records in st.drawn
-- treturn: int number of places, at most PLACES
local function sort_nearest(st, m)
	local drawn, order, before = st.drawn, st.order, st.n_order
	local n = 0

	for i = 1, m do
		drawn[i].unlisted = true
	end

	for i = 1, before do
		local e = order[i]

		if e.unlisted then
			n = n + 1
			order[n] = e
			e.unlisted = false
		end
	end

	for i = 1, m do
		local e = drawn[i]

		if e.unlisted then
			n = n + 1
			order[n] = e
			e.unlisted = false
		end
	end

	for i = m + 1, before do
		drawn[i], order[i] = false, false
	end

	st.n_order = m

	for i = 2, m do
		local e = order[i]
		local d2 = e.d2
		local j = i - 1

		while j > 0 do
			local other = order[j]

			if other.d2 <= d2 then
				break
			end

			order[j + 1] = other
			j = j - 1
		end

		order[j + 1] = e
	end

	local places = m < PLACES and m or PLACES

	for i = 1, m do
		order[i].place = i < places and places - i or 0
	end

	return places
end

--- Draws the frame's records with the nearest on top, and all texts and slots above every bar.
-- The calls still come in the order of `recs`, only the layers differ. Damage numbers beyond a record's share of layers
-- reach into those of the next nearer one.
-- tab: st drawing state
-- int: m number of records in st.drawn
-- number: dt frame's time step
-- bool: text whether texts are drawn
-- bool: grid whether status slots are drawn
-- treturn: int bars drawn
-- treturn: int records with slots drawn
-- treturn: int icons drawn in slots
-- treturn: int texts drawn in slots
-- treturn: int characters of those texts
local function draw_nearest(st, m, dt, text, grid)
	local drawn = st.drawn
	local places = sort_nearest(st, m)
	local top = 3 + BAR_LAYERS * places
	local share = math_floor((HUD_PANELS - top) / places)
	local bars, gr, gi, gt, gg = 0, 0, 0, 0, 0

	if share > TOP_LAYERS then
		share = TOP_LAYERS
	end

	for i = 1, m do
		local e = drawn[i]
		local place, xb, yb, A = e.place, e.px, e.py, e.pa
		local above = top + share * place

		if text and (e.n_num > 0 or e.dps_text or e.label) then
			-- texts' first layer is z + 2.
			texts(e, xb, yb, above - 2, A, dt)
		end

		if bar(st, e, xb, yb, 3 + BAR_LAYERS * place, A) then
			bars = bars + 1
		end

		if grid and e.g_n > 0 then
			-- grid_slots' lowest layer, a dark edge's with Outlined numbers on, is z + 8.
			grid_slots(e, xb, yb, above - 8, A)

			local cache = e.grid

			gr = gr + 1
			gi = gi + cache.ni
			gt = gt + cache.nt
			gg = gg + cache.gl
		end
	end

	return bars, gr, gi, gt, gg
end

--- Draws the records that are in view, and lists those with something to show for HealthbarsSight.lua's rays.
-- In view is what it is for a world marker: in reach, in front of the camera and on screen. That is tested on the pixel
-- the bar needs anyway, as Camera.inside_frustum is the dearest engine call of a bar.
-- Damage numbers only advance in view, so records and candidates with numbers are placed whatever they show.
-- tab: st drawing state
-- tab: recs records in the order in which the enemies appeared
-- int: n number of records
-- param: camera HUD's camera
-- tab: ui_renderer HUD's renderer
-- tab: render_settings HUD's render settings
-- number: dt frame's time step
-- ?bool: text whether the settings allow texts
-- ?tab: numc numbered candidates: enemies without a visible bar that still have damage numbers
-- ?int: n_numc number of numbered candidates
-- ?bool: grid whether any record has slots to draw
-- treturn: int bars drawn
function Draw.draw(st, recs, n, camera, ui_renderer, render_settings, dt, text, numc, n_numc, grid)
	-- No font, no text; no options, no grid (without a font only its icons).
	if text and not st.font_path then
		text = false
	end

	if grid and not st.g_opts_rb then
		grid = false
	end

	Draw.begin_frame(st, ui_renderer, render_settings, text, grid)

	local to_elements = st.Vector3_to_elements
	local Vector3 = st.Vector3
	local Unit_world_position = st.Unit_world_position
	local Camera_world_to_screen = st.Camera_world_to_screen
	local camera_position = st.Camera_local_position(camera)
	local cx, cy, cz = to_elements(camera_position)
	local fx, fy, fz = to_elements(st.Quaternion_forward(st.Camera_local_rotation(camera)))
	local near = st.Camera_near_range(camera)
	local resolution = st.resolution
	local screen_w, screen_h = resolution.width, resolution.height
	local check = st.dev and st.dev.frustum_check
	local offset_x, offset_y, offset_z = st.offset_x, st.offset_y, st.offset_z
	local max_distance = st.max_distance
	local max_distance_sq = max_distance * max_distance
	local fade_min, fade_max = st.fade_min, st.fade_max
	local fade_from, fade_to, fade_span, fade_delta, ease = st.fade_from, st.fade_to, st.fade_span, st.fade_delta, st.ease
	-- Read in every frame, as the game makes a new ALIVE for each game session
	local alive = ALIVE
	local inv = f_inv
	local seen = st.seen
	local n_seen = 0
	-- Records drawn, each of which takes a layer, and bars; then records with slots, their icons, texts and characters.
	-- With the nearest on top, `drawn` takes the m records to draw after the loop.
	local k = 0
	local bars = 0
	local gr, gi, gt, gg = 0, 0, 0, 0
	local drawn = st.nearest and st.drawn
	local m = 0

	st.camera_position = camera_position
	st.cx, st.cy, st.cz = cx, cy, cz

	for i = 1, n do
		local e = recs[i]
		local in_view = false
		local n_num = text and e.n_num or 0
		-- Something to draw at an alpha above 0; numbers are projected for their timers anyway.
		local shows = e.vis > 0 and
			(e.bar_on or n_num > 0 or text and (e.dps_text or e.label) or grid and e.g_n > 0)

		if shows or n_num > 0 then
			local unit = e.unit

			if alive[unit] then
				local node = e.node

				-- Looked up once while the enemy lives, but every frame once it dies: its body can be deleted while the
				-- bar still shows, and the handle may then name another unit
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

				-- In front of the near plane: the forward axis is a unit vector, so this is the depth.
				if d2 <= max_distance_sq and fx * dx + fy * dy + fz * dz > near then
					local anchor = Vector3(x, y, z)
					local X, Y = to_elements(Camera_world_to_screen(camera, anchor))

					in_view = X >= 0 and X <= screen_w and Y >= 0 and Y <= screen_h

					if check then
						check_frustum(st, camera, anchor, in_view, false)
					end

					if in_view then
						local a = 0
						local A = 0

						if shows then
							e.ax, e.ay, e.az, e.d2 = x, y, z, d2
							n_seen = n_seen + 1
							seen[n_seen] = e

							local alpha = e.alpha

							if alpha > 0 then
								local distance = math_sqrt(d2)
								local fade

								if distance > fade_max then
									fade = fade_from
								elseif distance < fade_min then
									fade = fade_to
								else
									fade = fade_from + ease(1 - (distance - fade_min) / fade_span) * fade_delta
								end

								a = alpha * fade
								A = f_A0 * a
							end
						end

						if A > 0 and drawn then
							m = m + 1
							drawn[m] = e
							e.px, e.py, e.pa = X * inv, Y * inv, A
						elseif A > 0 then
							-- Without the nearest on top: the world markers' layers, 10 more per record drawn before it
							local layer = k * 10

							if layer > 300 then
								layer = 300
							end

							local xb = X * inv
							local yb = Y * inv
							local z = 3 + layer

							if n_num > 0 or text and (e.dps_text or e.label) then
								texts(e, xb, yb, z, A, dt)
							end

							if bar(st, e, xb, yb, z, A) then
								bars = bars + 1
							end

							if grid and e.g_n > 0 then
								grid_slots(e, xb, yb, z, A)

								local cache = e.grid

								gr = gr + 1
								gi = gi + cache.ni
								gt = gt + cache.nt
								gg = gg + cache.gl
							end

							k = k + 1
						elseif n_num > 0 then
							-- In view but transparent, or under a HUD alpha of 0.
							numbers(e, dt)
						end
					end
				elseif check and d2 <= max_distance_sq then
					-- In reach but not in front of the near plane: the engine should say outside as well
					check_frustum(st, camera, Vector3(x, y, z), false, true)
				end
			end
		end

		e.in_view = in_view
	end

	if m > 0 then
		k = m
		bars, gr, gi, gt, gg = draw_nearest(st, m, dt, text, grid)
	end

	-- Numbered candidates draw nothing and take no ray and no layer, but in view their numbers advance. The projection
	-- is the records loop's, written out.
	local n_nc_view = 0

	if text and n_numc and n_numc > 0 then
		for i = 1, n_numc do
			local e = numc[i]
			local unit = e.unit
			local in_view = false

			if e.n_num > 0 and alive[unit] then
				local node = e.node

				if node == 0 then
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

				if d2 <= max_distance_sq and fx * dx + fy * dy + fz * dz > near then
					local anchor = Vector3(x, y, z)
					local X, Y = to_elements(Camera_world_to_screen(camera, anchor))

					in_view = X >= 0 and X <= screen_w and Y >= 0 and Y <= screen_h

					if check then
						check_frustum(st, camera, anchor, in_view, false)
					end

					if in_view then
						numbers(e, dt)
						n_nc_view = n_nc_view + 1
					end
				elseif check and d2 <= max_distance_sq then
					check_frustum(st, camera, Vector3(x, y, z), false, true)
				end
			end

			e.in_view = in_view
		end
	end

	st.n_seen = n_seen
	st.n_drawn = k
	st.n_bars = bars
	st.n_texts = f_n_texts + f_n_dps
	st.n_dps = f_n_dps
	st.n_nc_view = n_nc_view
	st.n_grid_records = gr
	st.n_grid_icons = gi
	st.n_grid_texts = gt
	st.n_grid_glyphs = gg

	return bars
end

return Draw
