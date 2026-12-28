-- Engine stand-ins for HealthbarsDraw.lua (test_draw.lua and the twin of test_r_parity.lua). A pinhole
-- camera at `camera.pos` looking along +y, 1920 x 1080 with a 90 degree horizontal view and its near
-- plane at `camera.near`, screen y growing upwards as world markers read it. A unit's place comes from
-- `positions[unit]`, a table with x, y, z (its root) and head (whether it has a head node): its head
-- node (index 7) is 1.6 m above the root, and without a head only the root (index 1) exists; an index
-- the unit has no node for is an error, as is any unit call on a unit that is not ALIVE. Every call is
-- counted by name, and the draw calls are kept with copies of their arguments: `kind` "rect",
-- "bitmap" or "text". `status_text_options` is Healthbars.lua's native with the game's answer
-- written out (test_load.lua checks the native against the game's UIFonts).

local DrawStubs = {}

local RENDER_PASS_LAYER = 64
-- Gui.RenderPass: the engine's value is not in the source; any number that shows a + against a bor.
local GUI_RENDER_PASS = 0x10000

DrawStubs.RENDER_PASS_LAYER = RENDER_PASS_LAYER
DrawStubs.GUI_RENDER_PASS = GUI_RENDER_PASS

-- Healthbars.lua's status_text_options: what UIFonts.get_font_options_by_style gives for the text
-- pass's style, DefaultPassStyles.text with the slot's alignments merged over a clone (line spacing
-- 1.2, the drop shadow, character_spacing nil; scripts/managers/ui/ui_fonts.lua:55-61), a new map
-- per call, and that style's keys the draw checks.
function DrawStubs.status_text_options(horizontal, vertical)
	return {
		line_spacing = 1.2,
		horizontal_alignment = "h_" .. horizontal,
		vertical_alignment = "v_" .. vertical,
		shadow = true,
	}, {
		text_horizontal_alignment = horizontal,
		text_vertical_alignment = vertical,
		debug_draw_box = false,
	}
end

-- G: the test environment's globals (ALIVE, bit, table); positions: unit -> { x, y, z, head }.
function DrawStubs.new(G, positions)
	local e = { counts = {}, draws = {}, positions = positions }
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
		-- The options are copied key by key, so a test sees every key the call had.
		Gui2_slug_text = function(gui, text, font, font_size, position, size, options)
			count("Gui2.slug_text")

			local keys = {}

			for key, value in pairs(options) do
				keys[key] = value
			end

			keys.color = copy(options.color)
			e.draws[#e.draws + 1] = { kind = "text", gui = gui, text = text, font = font, font_size = font_size,
				pos = copy(position), size = copy(size), color = keys.color, options = keys }
		end,
		Gui_RenderPass = GUI_RENDER_PASS,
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

			local p = positions[unit]

			assert(node == 1 or node == 7 and p.head, "Unit.world_position with a node the unit has not")

			return { p.x, p.y, p.z + (node == 7 and 1.6 or 0) }
		end,
		Unit_has_node = function(unit, name)
			count("Unit.has_node")
			assert(G.ALIVE[unit], "Unit.has_node on a unit that is not ALIVE")

			return positions[unit].head and name == "j_head"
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
		status_text_options = DrawStubs.status_text_options,
	}

	return e
end

return DrawStubs
