-- Draws the bars of Path R's healthbar HUD element: where each record's bar is on screen, and its
-- rects and end cap, straight into the HUD's gui. The result is meant to be the world-marker
-- element's, call for call, for a marker with the same bar.
--
-- Where (the world-marker element's update [src hud_element_world_markers.lua:246-494]). Per frame,
-- the camera's local position and forward axis. Per record with something to show: the anchor is
-- the head node's position plus the template's position offset (0.4 up); a bar is drawn when the
-- anchor is no further than the template's max distance (25 m), not behind the camera, and inside
-- the frustum; Camera.world_to_screen gives its pixel. The template has no screen clamp, pixel
-- offset or check_widget_visible, so nothing else decides [src HealthbarMarker.lua:110-114;
-- hud_element_world_markers.lua:339-431]. The frustum test is made on that pixel and the depth
-- (Draw.draw says why); the distance and the behind test are computed here from the elements, in
-- doubles where the element uses the engine's Vector3 [inferred: a difference only within float
-- precision at the 25 m edge, where the bar is at 0.1 alpha, and at 90 degrees off the view].
--
-- What (UIWidget.draw of the marker's widget [src ui_widget.lua:324-709, 712-745], its rect and
-- texture passes [src ui_passes.lua:83-150, 558-588] and UIRenderer.draw_rect and
-- script_draw_bitmap [src ui_renderer.lua:195-247, 832-890]). The marker widget's bar passes, in
-- their order: background, ghost, fill (the max-health pass is always 0 wide and drawn by nobody),
-- shield line, end cap. Positions follow UIWidget's float order: the pivot (0) plus the pixel times
-- the inverse HUD scale, plus the alignment, plus the style offset, then times the HUD scale with
-- Gui.scale_vector3's 1-px floor (x and y above 0 become at least 1; z is not scaled) [runtime: the
-- B0 call-cost probe]. Without st.nearest the layer is start_layer + 3 (screen 2 + pivot 1) + 10 per
-- bar drawn before it, at most 300, + the pass's own layer [src hud_element_world_markers.lua:603-606;
-- hud_element_world_markers_definitions.lua:4-20; ui_workspace_settings.lua:4-15]. The
-- colour is the pass colour with its alpha times the HUD and renderer alpha, the record's alpha and
-- the distance fade, in UIWidget's order, and its RGB times the colour intensity. The options table
-- has UIRenderer's keys: color, snap_pixel_positions (only at a scale of 1 or more) and
-- render_pass (a base render pass, "_hdr" when the render settings ask for it); the end cap's
-- material flags are the render settings' plus GUI_RENDER_PASS_LAYER with a render pass flag.
--
-- In the game st.nearest is on: the same calls in the same order, on the layers draw_nearest gives them,
-- so that the nearest enemy's bar lies on top. The layers named in this comment are the ones without it.
--
-- Texts, when Draw.draw is given `text` (the settings allow one): a record's damage numbers, newest
-- first, then its DPS report, then its info label, before its bar, as the marker widget's logic
-- pass, its first, draws them [src HealthbarMarker.lua:472-606, 712-730]. The pass sits as UIWidget
-- places it: left-aligned on the pivot, vertically centred on it ((0 - 6) / 2), then moved by its
-- style's offset; a number then x_offset right and y_offset down, each older one
-- x_offset_between_numbers further right and one layer up, the DPS report dps_y_offset and the
-- label has_taken_damage_timer_y_offset above the newest's place.
-- UIRenderer.draw_text scales the position and the 600 x 6 box with UIResolution's 1-px floor and
-- leaves z alone, and script_draw_text adds the start layer, multiplies the colour's alpha by the
-- render settings' alpha and its RGB by the intensity, and fills five option keys:
-- material_flags (the render settings' or-ed into 0, plus GUI_RENDER_PASS_LAYER with a render pass
-- flag), flags (the font's render flags, plus Gui.RenderPass added with +), color, render_pass (the
-- base render pass, never "_hdr") and snap_pixel_positions [src ui_renderer.lua:387-443,
-- 1064-1073; ui_resolution.lua:23-39]. The font size follows RESOLUTION_LOOKUP.scale, not the HUD
-- scale, and the expand bonus is not scaled [src HealthbarMarker.lua:510-513, 559]. A number's
-- timers advance by the frame's dt in every frame its record is in view, drawn or not, as the
-- marker advances them in its logic pass or, for a transparent widget, in its update [src
-- HealthbarMarker.lua:1696-1706; hud_element_world_markers.lua:339-432, 494, 505-518]; out of view
-- they stay as they are. Numbered candidates (HealthbarsRecords.lua's numc) are projected the same
-- way and, in view, their numbers advance without being drawn, as a transparent marker's: they get
-- no ray and no layer.
--
-- The status grid, when Draw.draw is given `grid` (some record's slot cache draws something): after
-- its bar, a record's DoT and debuff slots in slot order, each an icon then a text, as the marker
-- widget's texture and text passes draw them after its bar passes [src HealthbarMarker.lua:806-857;
-- ui_widget.lua:240-256, 614-622, 655; ui_passes.lua:83-151, 744-818]. The slots come from the
-- record's slot cache, which HealthbarsLayout.lua's Layout.write_overhead fills as the marker's
-- writer fills its widget (grid_slots says how they are placed). Unlike the logic pass's texts, a
-- slot's text has the HUD scale for its font size and the text pass's options: its alignments, line
-- spacing and shadow, as UIFonts.get_font_options_by_style gives them for the pass's style, then
-- script_draw_text's five keys [src ui_passes.lua:744-747, 783; ui_fonts.lua:55-79].
--
-- Left out, as they cannot put a pixel on screen: rects 0 wide (the marker draws its background,
-- ghost and max-health passes 0 wide most of the time), and bars, texts and slots whose alpha is 0.
-- The marker counts every marker in view for its layers, also transparent ones and other marker
-- types; here only the records drawn count (a bar, or a record's texts or slots alone), so the
-- layers are the marker's in a scene of visible healthbars only [inferred
-- hud_element_world_markers.lua:536-616].
--
-- Per frame, Vector3 sizes and Color values that many bars share (the end cap's size, a full
-- fill or shield line, the colours at the frame's own alpha) are made once [inferred: the engine
-- reads them during the call, as it does a Vector3 the world-marker element passes to every ray of
-- a frame, hud_element_world_markers.lua:812-822]. Engine calls per bar: 6 to place it, 3 for a
-- full fill and 3 for the end cap (2 each with a shared colour), 1 more for a fill that is not full
-- (its size), and 4 for a background, ghost or shield line (3 with a shared colour, the shield's 2
-- when full). A bar in view at alpha 0 costs 4 (placed, no pixel). The head node's lookup (1 or 2)
-- runs once per record, and in every frame of a dying one. A text costs 3: its position, its
-- colour and Gui2.slug_text, 2 with the frame's shared colour; a frame with texts makes their box
-- once. A slot's icon costs 3 (its position, its colour and Gui2.bitmap) and its text 3 (its
-- position, its colour and Gui2.slug_text); an icon with a dark edge (Sanctification's, icon_edge)
-- costs 9 more; a frame with slots makes their 25 x 25 size once. The
-- world-marker element spends 6 on each: a Vector3, a Vector2, two Gui.scale_vector3, the colour and
-- the call [src ui_widget.lua:655; ui_passes.lua:132-133, 787-792; ui_renderer.lua:227, 256, 411,
-- 439]. A numbered candidate costs 2 (its position), 5 within reach and in front of the camera; the
-- advance of its numbers costs none.
--
-- The records in view with something to show are listed, in spawn order, with their anchor and
-- squared distance, for HealthbarsSight.lua's rays.
--
-- Nothing here requires a file or reads a global except ALIVE, once per frame (the game makes a new
-- one per game session [src position_lookup_manager.lua:40, 44]). No table, closure or string is
-- created per frame.
-- Labels in comments: [src F:n] confirmed in the source, [runtime] confirmed in the game,
-- [inferred] follows from the cited code but was not observed. HealthbarMarker.lua is 998ccc2's,
-- frozen as tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua.

local Draw = {}

local math_floor = math.floor
local math_sqrt = math.sqrt

-- The marker widget's pass layers [src HealthbarMarker.lua:714-786].
local LAYER_BACKGROUND = 0
local LAYER_GHOST = 2
local LAYER_FILL = 3
local LAYER_SHIELD = 5
local LAYER_CAP = 4

-- The layers with the nearest on top (st.nearest, draw_nearest): two bands above the pivot's layer 3. The
-- lower one holds every record's bar, BAR_LAYERS each (LAYER_BACKGROUND to LAYER_SHIELD). The upper one
-- holds its texts and slots: a slot's dark edge, icon, shadow and number take 4 layers, and each damage
-- number lies one above the next newer one. So there the records share the layers left under the HUD's
-- panels, which start at HUD_PANELS [src ui_hud_settings.lua:3], up to TOP_LAYERS each: 12 with up to 16
-- records, 4 with PLACES. Records beyond PLACES share the lowest place.
local BAR_LAYERS = 6
local TOP_LAYERS = 12
local PLACES = 29
local HUD_PANELS = 301

-- Slots of the pass colours and of the colours shared per frame.
local BACKGROUND = 1
local GHOST = 2
local FILL = 3
local SHIELD = 4
local CAP = 5

-- The texts' constants that texts() does not have as literals (see Draw.new): the logic pass's box,
-- the numbers' font sizes and the DPS report's, which the label shares, taken from the template by
-- Draw.new [src HealthbarMarker.lua:150-173, 204-218, 712-730].
local T_W = 0
local T_H = 0
local N_DEFAULT_FS = 0
local N_HUNDREDS_FS = 0
local N_DPS_FS = 0

-- This frame's constants, set by Draw.begin_frame and read by the bar functions below as upvalues
-- rather than as fields of the state: the game runs Lua without its JIT compiler, where a field
-- read is a table lookup and an upvalue read is not, and these are read several times per pass of
-- every bar [measured offline: the bar functions were a fifth of R1's time at 80 bars]. A frame's
-- bars are drawn after its begin_frame, never interleaved with another state's.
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
-- The texts' (Draw.begin_frame with `text`): the call, the font, the options, the start layer
-- (0 without one), the font sizes at RESOLUTION_LOOKUP.scale, the box (made on first use); the
-- numbers' colour slots, default, weak spot and critical [src HealthbarMarker.lua:155-164, 543-550],
-- each { R, G, B times the intensity, the Color shared per frame or false }; the logic pass's text
-- colour (the DPS report's and the label's): its alpha, its RGB times the intensity and its Color
-- shared per frame; the number pool and its drop, and the texts (DPS reports apart) and DPS reports
-- drawn this frame.
local f_slug_text = false
local f_font = false
local f_t_opts = false
local f_sl = 0
local f_fs_default = 0
local f_fs_hundreds = 0
local f_fs_dps = 0
local f_box = false
local f_white = false
local f_yellow = false
local f_orange = false
local f_tca = 0
local f_tr = 0
local f_tg = 0
local f_tb = 0
local f_tc = false
local f_pool = false
local f_num_drop = false
local f_n_texts = 0
local f_n_dps = 0
-- The status grid's (Draw.begin_frame with `grid`): the font (false without one: icons only), the
-- text options for right and bottom and for centred texts, and the slots' size (made on first use).
local f_gfont = false
local f_g_rb = false
local f_g_cc = false
local f_gsize = false
-- What the numbers of the frame's slots get (Layout.OUTLINE): 0 nothing, 1 a soft shadow, of the texture
-- f_soft, 2 a dark edge.
local f_outline = 0
local f_soft = false
-- The HUD's time of the frame, and the brightness of an icon that pulses since a time (Layout.pulse).
local f_now = 0
local f_pulse = false
-- The box of a slot's text that needs more than the slot's width: made by the frame's first such text;
-- make_gsize, which every frame with slots runs before any text, empties it.
local f_gwide = false

-- deps:
--   template            the core's table (HealthbarsCore.lua): get_bar_style, fade_settings,
--                       max_distance, position_offset, unit_node
--   Gui2_rect, Gui2_bitmap, Color_create (Color.create), Vector3, Vector3_to_elements,
--   Unit_world_position, Unit_has_node, Unit_node, Camera_local_position, Camera_local_rotation,
--   Quaternion_forward, Camera_near_range, Camera_world_to_screen, Camera_inside_frustum
--                       the engine's functions (inside_frustum only for the frustum_check knob)
--   dev                 the runtime's development knobs (frustum_check)
--   RENDER_PASS_LAYER   GuiMaterialFlag.GUI_RENDER_PASS_LAYER
--   bor                 bit.bor
--   resolution          RESOLUTION_LOOKUP, for render settings without a scale and the texts' font
--                       size
--   new_array           Script.new_array
--   Gui2_slug_text, Gui_RenderPass  Gui2.slug_text and Gui.RenderPass, for the texts
--   Numbers             HealthbarsNumbers.lua (configured), whose drop takes an expired number back
--   num_pool            the records' number pool (HealthbarsRecords.lua's num_pool)
--   span                optional: the records' { W }, the width in UI units of the bars without their own,
--                       read at every begin_frame; the template's by default
--   status_text_options optional, function(horizontal, vertical): a status slot's text options for
--                       those alignments, a new map, and its pass style (Healthbars.lua's native);
--                       without it no grid is drawn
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
	-- The pass options, shaped once with UIRenderer's keys [src ui_renderer.lua:221-247, 860-881].
	local options = {
		color = false,
		snap_pixel_positions = false,
		render_pass = false,
	}

	options.render_pass = nil

	-- The texts' options, shaped once with script_draw_text's five keys [src ui_renderer.lua:427-431].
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
	N_DEFAULT_FS = dns.default_font_size
	N_HUNDREDS_FS = dns.hundreds_font_size
	N_DPS_FS = dns.dps_font_size

	local default_color = named_color(dns.default_color)

	-- texts() and numbers() have the rest of the texts' constants as literal operands: the game runs
	-- Lua without its JIT compiler, where an upvalue costs a load and an instruction of its own and a
	-- literal operand neither. They are the logic pass's offset (-6 and 2; its x, -60, is the left end
	-- of the template's bar: texts() starts at the record's own, e.fill_x) and its vertical centring
	-- on the pivot ((0 - 6) / 2 = -3); a number's offsets (1 right, 15 down, 38 right per older one),
	-- its timers (gone at 3 s, expanding for 0.2 s, shrinking from 2 s over 1 s), its expand bonus
	-- (30), the newest's scales (1.2, and 1.5 when critical) and the default colour's alpha (255),
	-- which a shrinking number lowers for itself and every older one; the DPS report's (-24) and the
	-- label's (34) offsets [src HealthbarMarker.lua:150-173, 204-218, 480, 490, 513, 528-573, 595,
	-- 712-730]. So the template must keep them.
	assert(text_offset[1] == -W * 0.5 and text_offset[2] == -6 and text_offset[3] == 2 and (0 - T_H) / 2 == -3
		and dns.x_offset == 1 and dns.y_offset == 15 and dns.x_offset_between_numbers == 38
		and Numbers.DURATION == 3 and Numbers.EXPAND == 0.2 and Numbers.SHRINK_START == 2 and Numbers.SHRINK == 1
		and Numbers.BONUS == 30 and Numbers.FIRST_SCALE == 1.2 and Numbers.CRIT_SCALE == 1.5
		and default_color[1] == 255 and dns.dps_y_offset == -24 and dns.has_taken_damage_timer_y_offset == 34,
		"HealthbarsDraw: the template's text settings differ from texts()'s literals")

	-- The status grid's text options: for a slot's text at right and bottom (stacks and the like)
	-- and centred (numbers only and centred modes) [src HealthbarsLayout.lua's write_text_style],
	-- each the native's map with the text pass's own keys, then shaped once with script_draw_text's
	-- five, render_pass taken out again as t_opts's [src ui_renderer.lua:427-431].
	local status_text_options = deps.status_text_options
	local g_opts_rb, g_opts_cc = false, false
	local g_edge_rb, g_edge_cc, g_layout = false, false, false

	if status_text_options then
		local _, Layout = template.get_status()

		-- grid_slots, icon_edge and soft_shadow have the slots' size, their texts' wide box, their layers and
		-- the shadow's measures as literal operands.
		assert(Layout.ICON_SIZE == 25 and Layout.TEXT_WIDE == 29 and Layout.ICON_Z == 10 and Layout.TEXT_Z == 11 and
			Layout.EDGE_Z == 9 and 25 * Layout.EDGE_SHARE == 0.75 and Layout.SOFT_ALPHA == 255 and
			Layout.SOFT_CHAR == 0.6 and Layout.SOFT_HEIGHT == 0.72 and Layout.SOFT_PAD == 14 and Layout.SOFT_SIZE == 1.4 and
			Layout.SOFT_RISE == 0.66,
			"HealthbarsDraw: the status slots' size or layers differ from grid_slots()'s literals")

		local function options_for(horizontal, vertical)
			local o, pass_style = status_text_options(horizontal, vertical)

			-- The text pass's optional branches stay off, as they are for the marker's slots: no
			-- material, no fit to width, no box [src ui_passes.lua:763-779, 791-795, 809-816].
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
		-- The same without the shadow, for the numbers with a dark edge and the edge's copies.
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
		-- The frustum_check knob's counts (check_frustum): records and numbered candidates tested,
		-- those on which the draw's test and Camera.inside_frustum disagreed, and these split by
		-- which side said in view and, for the engine's, which half of the draw's test said no.
		n_frustum_checks = 0,
		n_frustum_mismatches = 0,
		n_frustum_draw_only = 0,
		n_frustum_engine_only_screen = 0,
		n_frustum_engine_only_near = 0,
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
		-- The bar passes in UI units, as create_widget_defintion built them: vertically centred on a
		-- pivot of size 0, (0 - height) / 2 [src ui_widget.lua:240-256], the fill and shield line at
		-- -width / 2 (the record's fill_x), the shield line 2 above the fill's centre, the end cap right-aligned
		-- [src HealthbarMarker.lua:690-786].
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
		-- The texts: the font's path array and render flags (Draw.attach_text), the options, the
		-- numbers' colours, the logic pass's text colour and the numbers' colour slots
		-- (Draw.begin_frame).
		font_path = false,
		font_flags = 0,
		t_opts = t_opts,
		num_colors = { default_color, named_color(dns.weakspot_color), named_color(dns.crit_color) },
		text_color = text_style.text_color,
		num_slots = { { 0, 0, 0, false }, { 0, 0, 0, false }, { 0, 0, 0, false } },
		-- The status grid's text options (false without the native: no grid).
		g_opts_rb = g_opts_rb,
		g_opts_cc = g_opts_cc,
		g_edge_rb = g_edge_rb,
		g_edge_cc = g_edge_cc,
		-- The slot layout, for the setting Outlined numbers (Layout.OUTLINE), and the soft shadow's texture:
		-- a function that gives it once it is loaded, else false.
		g_layout = g_layout,
		soft_shadow_material = template.soft_shadow_material or false,
		-- This frame's constants (Draw.begin_frame).
		gui = false,
		P = 1,
		inv = 1,
		A0 = 1,
		I = 1,
		flags = 0,
		start_layer = false,
		-- The HUD's time of this frame (HealthbarsRuntime.lua sets it before each draw), for the icons that
		-- pulse.
		now = 0,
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
		-- Whether overlapping records lie on each other by distance, the nearest on top (draw_nearest). The
		-- runtime sets it before each draw. Without it they lie in the order of `recs`, as the world markers'
		-- did, for comparisons with the marker file.
		nearest = false,
		-- For draw_nearest: this frame's drawn records, in the order of `recs`; the same, the nearest first,
		-- kept from frame to frame; and their number.
		drawn = deps.new_array(128),
		order = deps.new_array(128),
		n_order = 0,
		-- In the last frame: records drawn (each takes a layer), bars, texts and DPS reports drawn,
		-- the numbered candidates in view, and the records with slots drawn, their icons, their texts
		-- and the texts' characters.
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

-- The font of the texts, at every attach: the font manager's data for the text style's font
-- (Managers.font:data_by_type, as UIRenderer reads it [src ui_fonts.lua:11-13]). Its path array is
-- kept, which the font manager fills again in place when the language changes [src
-- ui_font_manager.lua:74-82]. Without the data no text is drawn.
function Draw.attach_text(st, font_data)
	st.font_path = font_data and font_data.path or false
	st.font_flags = font_data and font_data.render_flags or 0
end

-- The status grid's part of Draw.begin_frame, a function of its own (LuaJIT allows a function 60
-- upvalues): script_draw_text's per-frame keys into both text options, and the font, which is the
-- logic pass's, nameplates (Draw.attach_text) [src HealthbarMarker.lua:208-213, 701, 843].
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

-- The frame's constants from the renderer and the render settings, as UIRenderer.begin_pass,
-- UIWidget.draw and UIRenderer's draw functions read them [src ui_renderer.lua:33-43, 195-247,
-- 544-559, 832-890; ui_widget.lua:336-367]. With `text` also the texts', and with `grid` the status
-- slots' texts', as script_draw_text reads them [src ui_renderer.lua:387-443; HealthbarMarker.lua:
-- 510-513]: the same five option keys for both, made once.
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

	-- The same values as upvalues for the bar functions.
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
		-- script_draw_text's per-frame keys: the render settings' material flags or-ed into 0, with
		-- the render pass layer under a render pass flag; the font's render flags, plus
		-- Gui.RenderPass added with +; the base render pass (never "_hdr"); the bars' pixel snap.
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
			local num_colors = st.num_colors
			local slots = st.num_slots
			local text_color = st.text_color

			t_opts.material_flags = text_flags
			t_opts.flags = font_flags
			t_opts.render_pass = render_pass
			t_opts.snap_pixel_positions = text_snap

			-- The RGB of each colour times the intensity, as script_draw_text multiplies it per
			-- text, made once per frame: the same products.
			for i = 1, 3 do
				local c = num_colors[i]
				local slot = slots[i]

				slot[1] = c[2] * I
				slot[2] = c[3] * I
				slot[3] = c[4] * I
				slot[4] = false
			end

			f_font = st.font_path
			f_t_opts = t_opts
			f_sl = st.start_layer or 0
			f_fs_default = N_DEFAULT_FS * RS
			f_fs_hundreds = N_HUNDREDS_FS * RS
			f_fs_dps = N_DPS_FS * RS
			f_box = false
			f_white = slots[1]
			f_yellow = slots[2]
			f_orange = slots[3]
			f_tca = text_color[1]
			f_tr = text_color[2] * I
			f_tg = text_color[3] * I
			f_tb = text_color[4] * I
			f_tc = false
			f_pool = st.num_pool
			f_num_drop = st.Numbers.drop
		end

		if grid then
			begin_grid(st, text_flags, font_flags, render_pass, text_snap)
		end
	end

	f_n_texts = 0
	f_n_dps = 0
	f_gsize = false
end

-- The HUD is destroyed: its renderer's gui, the last frame's camera position and the engine values
-- kept for the frame are let go, here and in the frame's upvalues. The next draw sets them again
-- (Draw.begin_frame, Draw.draw).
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
	f_tc = false
	f_pool = false
end

-- Pass colour `i` at alpha A: a new Color, or at the frame's own alpha one made once per frame.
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

-- One rect: position and width in UI units, height in pixels; `size` when shared. The layer is the
-- render settings' start layer + the bar's layer + the pass's own [src ui_widget.lua:621;
-- ui_renderer.lua:852-854].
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

-- The bar of record `e` on its pivot (xb, yb) in UI units at layer z (Draw.draw), at an alpha A
-- above 0 (the HUD's alpha times the record's alpha and the distance fade). Returns whether it drew
-- anything.
local function bar(st, e, xb, yb, z, A)
	if not e.bar_on then
		return false
	end

	local P = f_P
	-- Widths are 0 or more; anything above 0 draws at least 1 px.
	local bar_y = yb + f_bar_y
	local bar_h = f_bar_h
	local start_layer = f_start_layer
	-- The fill and the end cap, which every bar has, are drawn with rect() and color_of() written
	-- out: two to four calls fewer per bar, which counts without the JIT compiler. The same
	-- expressions in the same order, so the same values.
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

	-- The end cap: right-aligned on the pivot, then moved by the fill's width.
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

-- The texts' box: the pass's 600 x 6, scaled as UIRenderer.draw_text scales it (UIResolution's 1-px
-- floor, below), made by the frame's first text.
local function make_box()
	local P = f_P
	local bw = T_W * P
	local bh = T_H * P
	local box = f_Vector3(bw < 1 and 1 or bw, bh < 1 and 1 or bh, 0)

	f_box = box

	return box
end

-- Damage number colour `slot` at the default colour's alpha and the frame's own alpha A, as
-- script_draw_text makes it, made by its first number of the frame.
local function shared_number_color(slot, A)
	local color = f_Color_create(255 * A, slot[1], slot[2], slot[3])

	slot[4] = color

	return color
end

-- The logic pass's text colour at the frame's own alpha A, as script_draw_text makes it, made by the
-- frame's first DPS report or label.
local function shared_text_color(A)
	local color = f_Color_create(f_tca * A, f_tr, f_tg, f_tb)

	f_tc = color

	return color
end

-- The damage numbers of entry `e` where they are not drawn (a transparent record, a numbered
-- candidate in view): only their timers advance, as in the marker's update for a transparent widget
-- [src HealthbarMarker.lua:1696-1706], by the rules of texts() below, which writes the same fields.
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

-- The texts of record `e` on its pivot (xb, yb) in UI units at layer z (Draw.draw), at alpha A: the
-- logic pass's place in UIWidget's order (the pivot, the centring, the offset), HM's offsets after
-- it [src HealthbarMarker.lua:472-494, 498-606, 714-717]. In the logic pass's order: the damage
-- numbers, then the DPS report while it shows, then the info label, both at the newest number's x and
-- z, dps_y_offset and has_taken_damage_timer_y_offset above the numbers, at the DPS font size, in the
-- pass's text colour. Draw.new checks the literals against the template.
--
-- A text's position is in UI units, as UIRenderer.draw_text scales it (UIResolution.scale_vector:
-- x and y times the HUD scale, those above 0 at least 1 px, z as it is) and script_draw_text adds the
-- start layer [src ui_renderer.lua:387-443, 1064-1073; ui_resolution.lua:23-39]; its colour is the
-- number's or the text colour with its alpha times A: a new Color, or at the frame's own alpha (and,
-- for a number, at the default colour's alpha) one made once per frame.
--
-- The damage numbers, newest first, as the marker's logic pass walks them [src
-- HealthbarMarker.lua:498-590]: a number whose time has run out (time / 3 >= 1, the same as
-- time >= 3) is taken out (NUM.drop) but drawn once more, the others' time grows by dt first; a
-- critical number re-arms its expand in every frame, so it never shrinks; an expanding number grows
-- by the bonus, 30 times 1 - etime / 0.2 clamped to 0..1, and once that reaches 1 (etime >= 0.2),
-- where the bonus is + 0 to a font size above 0, it starts to shrink at 2 s, over 1 s, which lowers
-- its alpha and that of every older number after it; the newest is scaled up. The steps of x and y
-- stay apart: (y - 3) - 6 is not always y - 9 in floating point. The newest is drawn before the
-- loop of the older ones at the record's x and z, which (x0 + 0 * 38 and z0 + 0) it shares with the
-- DPS report and the label.
--
-- The function is long because the interpreter pays for every call and every upvalue read: the
-- per-text helpers written out, and the per-record values (the newest's x and z, the numbers' y)
-- made once, give the same values in the same order.
local function texts(e, xb, yb, z, A, dt)
	-- (xb + the bar's left end) + 1, ((yb + -3) + -6) + 15 and z + 2: the pass's offset and centring,
	-- then x_offset and y_offset.
	local x0 = (xb + e.fill_x) + 1
	local y0 = ((yb + -3) + -6) + 15
	local P = f_P
	local px0 = x0 * P

	if px0 < 1 and x0 > 0 then
		px0 = 1
	end

	-- The start layer's add; without one 0 + z0, which is z0 as z0 is 5 or more.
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

		-- The newest.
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
		local font_size = f_fs_default

		if not (value <= 99) then
			font_size = f_fs_hundreds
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

				font_size = font_size + 30 * (1 - progress)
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
			color = f_Color_create(ta * A, slot[1], slot[2], slot[3])
		elseif not color then
			color = shared_number_color(slot, A)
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

		-- The older ones, each 38 further right and a layer up.
		node = older

		if node then
			local o = 1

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
				font_size = f_fs_default

				if not (value <= 99) then
					font_size = f_fs_hundreds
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

						font_size = font_size + 30 * (1 - progress)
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
					color = f_Color_create(ta * A, slot[1], slot[2], slot[3])
				elseif not color then
					color = shared_number_color(slot, A)
				end

				local x = x0 + o * 38
				local px = x * P

				if px < 1 and x > 0 then
					px = 1
				end

				options.color = color
				f_slug_text(f_gui, value, f_font, font_size, f_Vector3(px, py, f_sl + (z0 + o)), box, options)
				o = o + 1
				node = older
			until not node

			f_n_texts = f_n_texts + o
		else
			f_n_texts = f_n_texts + 1
		end
	end

	local dps_text = e.dps_text

	if dps_text then
		local color = f_tc

		if A ~= f_A0 then
			color = f_Color_create(f_tca * A, f_tr, f_tg, f_tb)
		elseif not color then
			color = shared_text_color(A)
		end

		-- y0 - dps_y_offset, which is -24.
		local y = y0 + 24
		local py = y * P

		if py < 1 and y > 0 then
			py = 1
		end

		if not box then
			box = make_box()
		end

		local options = f_t_opts

		options.color = color
		f_slug_text(f_gui, dps_text, f_font, f_fs_dps, f_Vector3(px0, py, zs), box, options)
		-- Counted into st.n_texts at the end of Draw.draw.
		f_n_dps = f_n_dps + 1
	end

	local label = e.label

	if label then
		local color = f_tc

		if A ~= f_A0 then
			color = f_Color_create(f_tca * A, f_tr, f_tg, f_tb)
		elseif not color then
			color = shared_text_color(A)
		end

		-- y0 - has_taken_damage_timer_y_offset, which is 34.
		local y = y0 - 34
		local py = y * P

		if py < 1 and y > 0 then
			py = 1
		end

		if not box then
			box = make_box()
		end

		local options = f_t_opts

		options.color = color
		f_slug_text(f_gui, label, f_font, f_fs_dps, f_Vector3(px0, py, zs), box, options)
		f_n_texts = f_n_texts + 1
	end
end

Draw.texts = texts

-- The status slots' size: the passes' 25 x 25, scaled as the texture and text passes scale it
-- (Gui.scale_vector3: the 1-px floor), made by the frame's first slot [src ui_passes.lua:132-133,
-- 787-792].
local function make_gsize()
	local s = 25 * f_P
	local size

	if s < 1 then
		size = f_Vector3(1, 1, 0)
	else
		size = f_Vector3(s, s, 0)
	end

	f_gsize = size
	-- Last frame's.
	f_gwide = false

	return size
end

-- The wide box of a slot's text (Status.present's wide), 29 x 25, scaled as the text pass scales it:
-- made by the frame's first text that needs it.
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

-- The dark edge of an icon that has one (a slot cache's `edge`), under the icon at the pixel (px, py) after
-- its 1-px floor: four copies of it in black, each 0.75 units, at least 0.75 px, towards one corner, one
-- layer below the icons (z). `a` is the icon's own alpha; the copies take its square, as they overlap: with
-- `a` itself the edge, and the icon over it, would stay dark while the bar fades.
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

-- The soft shadow behind a slot's number (Outlined numbers): the frame's round dark texture in `shade`, 1.4
-- times as large as the number's estimated size with 14 units added in both directions (Layout.SOFT_...).
-- `right` is the right edge of the text's box in pixels, `w` the box's width, py its top, `z` the layer
-- between the icon and the number.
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

-- The dark edge around a slot's number (Outlined numbers): four copies of it in `shade`, moved as
-- icon_edge's, in the layer between the icon and the number, `z`. By far the dearest thing a slot draws: a
-- text costs the engine about ten times an icon.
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

-- The status grid of record `e` on its pivot (xb, yb) in UI units at layer z (Draw.draw), at alpha
-- A > 0: the slots of its slot cache (HealthbarsLayout.lua's Layout.write_overhead), in slot order,
-- each its icon then its text, as the marker widget's texture and text passes draw them after its
-- bar [src HealthbarMarker.lua:806-857; ui_widget.lua:240-256, 614-622, 655; ui_passes.lua:83-151,
-- 744-818; ui_renderer.lua:201-258, 387-443].
--
-- Both passes are 25 x 25 and centred on the pivot of size 0, (0 - 25) / 2 = -12.5, then moved by
-- the slot's offset (times the widget's scale of 1), in UIWidget's float order; the icon sits at
-- layer z + 10, the text at z + 11, both plus the start layer. Position and size are scaled as
-- Gui.scale_vector3 scales them (the HUD scale, x and y above 0 at least 1 px, z as it is). A text's
-- font size is its style's times the HUD scale, at least 1 [src ui_passes.lua:781-783]. A text with a
-- wide box (s.wx, its offset across) has a pass of 29 x 25, (0 - 29) / 2 = -14.5. Each colour
-- is its style's with the alpha times A and the RGB times the intensity, as script_draw_bitmap and
-- script_draw_text make it: a new Color per call. The icon takes the bars' options and material
-- flags, the text the slot's alignment options with script_draw_text's keys (Draw.begin_frame).
-- Draw.new checks the literals against the layout.
--
-- With Outlined numbers on (f_outline) each text has a soft shadow or a dark edge below it, at layer z + 10,
-- and the icons go down to z + 9. Both are black at the number's own alpha A, the edge's copies at its
-- square, as they overlap (icon_edge).
--
-- The icon of an effect that is about to end (s.warn, the setting Warn before effects end) has its RGB times
-- its pulse (Layout.pulse) too, but not on a dying enemy, whose effects run on and end unrenewed.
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

-- The frustum_check knob, for a record or numbered candidate in reach: Camera.inside_frustum's
-- answer for `anchor` against the draw's own, `in_view`. `by_depth` is whether the draw's depth
-- test already said no (behind the camera or not in front of its near plane), so an engine "inside"
-- there points at the near half of the test and one past the depth test at the screen half (the
-- pixel space or the field of view).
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

-- The m records drawn in this frame (st.drawn) into st.order, the nearest first, and each one's place: the
-- number of records it lies on, at most PLACES - 1; from the PLACES-th on they share the lowest. The list
-- starts from the last frame's order, which rarely changes, so the insertion sort takes about one comparison
-- a record. Equally near ones keep their order. No margin: in a crowd one would leave clearly farther records
-- on top, through those in between.
--
-- Entries are pooled: one in the last frame's list may stand for another enemy now, or for none. Only those
-- drawn in this frame stay, each once (e.unlisted: drawn, and not in the list yet).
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

-- Draws the m records of st.drawn (Draw.draw projected them: e.px and e.py, the pivot in UI units, and
-- e.pa, the alpha) so that where they overlap the nearest lies on top, in two bands: all bars below, and
-- all texts, icons and numbers above every bar, so that no bar covers a number. The calls come in the order
-- of `recs`, as without it; only the layers differ. Damage numbers beyond a record's share of the upper band
-- reach into the next nearer one's place.
-- Returns the bars drawn, and the records with slots drawn, their icons, texts and the texts' characters.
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

-- Draws every record in `recs[1..n]` (spawn order) that is in view and visible, from `camera`.
-- Returns the number of bars drawn. Also lists the records in view with something to show
-- (st.seen[1..st.n_seen]) and keeps the camera position (st.camera_position, st.cx, st.cy, st.cz)
-- for HealthbarsSight.dispatch.
--
-- With `text` (the settings allow a text; dt is the frame's) a record's damage numbers, DPS report
-- and info label are drawn before its bar, and a record with numbers is projected whatever it
-- shows: in view, its numbers advance, drawn or not. Every record drawn takes a layer, a text-only
-- one too. The numbered candidates numc[1..n_numc] are projected after the records, only to
-- advance their numbers in view (st.n_nc_view counts them). Without `text` (R1's callers pass none
-- of the four) only bars are drawn, and no text field of a record is read.
--
-- With `grid` (some record's slot cache draws something) a record's status slots (e.g_n of them,
-- in e.grid) are drawn after its bar, and a record with slots and nothing else to show is drawn
-- too: it takes a layer and its rays, as a marker that shows only its grid. Without `grid` (R1's
-- and R2's callers pass none) no grid field of a record is read.
--
-- With st.nearest the records are only projected here and drawn after the loop, by draw_nearest.
--
-- In view, as the world-marker element decides it for a marker of this template: in reach, not
-- behind the camera, and inside the frustum [src hud_element_world_markers.lua:339-431]. The
-- frustum test is made here on the pixel Camera.world_to_screen returns, which the bar needs
-- anyway: in front of the near plane and within the screen, RESOLUTION_LOOKUP's size. For an
-- anchor point that is the frustum's four sides and its near plane; its far plane lies far beyond
-- the 25 m reach [inferred]. That saves Camera.inside_frustum, the dearest engine call of a bar
-- (0.23 µs, R-00). The development knob frustum_check also asks Camera.inside_frustum for every
-- record and numbered candidate in reach, before the depth test as well as after it, and counts the
-- ones on which the two disagree (check_frustum), to check the equivalence in the game.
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
	local alive = ALIVE
	local inv = f_inv
	local seen = st.seen
	local n_seen = 0
	-- Records drawn, each of which takes a layer, and bars drawn; records with slots drawn, their
	-- icons, texts and the texts' characters (counted per record from its slot cache, in locals, which
	-- cost less than upvalues).
	local k = 0
	local bars = 0
	local gr, gi, gt, gg = 0, 0, 0, 0
	-- With the nearest on top: the records to draw after the loop.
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
								-- The world-marker element's distance fade [src
								-- hud_element_world_markers.lua:596-599, 622-643].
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
						-- bar() draws exactly when A > 0 and the bar is on, so without texts and
						-- slots k counts the bars drawn, as before.
						elseif A > 0 then
							-- The record's pivot in UI units and its layer, for its texts, its bar and
							-- its slots: 3 (screen 2 + pivot 1) + 10 per record drawn before it, that
							-- part at most 300; texts(), bar() and grid_slots() add the start layer [src
							-- hud_element_world_markers.lua:603-606;
							-- hud_element_world_markers_settings.lua:4-5;
							-- hud_element_world_markers_definitions.lua:4-20].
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

							-- After the bar, as the marker widget's slot passes follow its bar passes.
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
					-- In reach, behind the camera or not in front of its near plane: the engine should
					-- say outside as well.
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

	-- Numbered candidates: transparent, so nothing is drawn and they take no ray and no layer; their
	-- numbers advance in the frames they are in view, as a transparent marker's do [src
	-- HealthbarMarker.lua:1696-1706; hud_element_world_markers.lua:339-432, 494, 505-518]. The
	-- projection is the records loop's, written out. A candidate is never dying, so its node is
	-- looked up once, as a live record's.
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
