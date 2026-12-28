-- Engine natives as stand-ins. Every native is a small Lua function; with COUNT on, each call is also
-- counted by name, so a run can report how many engine calls a mod makes per frame. Timing runs use
-- COUNT off, so counting overhead never enters the measured time.
local M = {}

M.counts = {}
M.counting = false

local counts = M.counts

local function counter(name)
	return function()
		if M.counting then
			counts[name] = (counts[name] or 0) + 1
		end
	end
end

-- Wraps fn so a call is counted under name when counting is on.
local function native(name, fn)
	return function(...)
		if M.counting then
			counts[name] = (counts[name] or 0) + 1
		end

		return fn(...)
	end
end

M.native = native

-- Vectors ----------------------------------------------------------------------------------------
-- An engine Vector3 is userdata; reading .x or [1] and arithmetic go through native metamethods.
local vmt = {}
local vec_count = native("Vector3.field", function() end)

local function vec(x, y, z)
	return setmetatable({ x or 0, y or 0, z or 0 }, vmt)
end

M.vec = vec

local KEY = { x = 1, y = 2, z = 3 }

vmt.__index = function(v, k)
	if M.counting then
		counts["Vector3.field"] = (counts["Vector3.field"] or 0) + 1
	end

	local i = KEY[k]

	if i then
		return rawget(v, i)
	end

	return nil
end

vmt.__newindex = function(v, k, value)
	if M.counting then
		counts["Vector3.field"] = (counts["Vector3.field"] or 0) + 1
	end

	rawset(v, KEY[k] or k, value)
end

local function arith(name, f)
	return function(a, b)
		if M.counting then
			counts["Vector3.arith"] = (counts["Vector3.arith"] or 0) + 1
		end

		return f(a, b)
	end
end

vmt.__add = arith("add", function(a, b) return vec(a[1] + b[1], a[2] + b[2], a[3] + b[3]) end)
vmt.__sub = arith("sub", function(a, b) return vec(a[1] - b[1], a[2] - b[2], a[3] - b[3]) end)
vmt.__mul = arith("mul", function(a, b)
	if type(a) == "number" then
		return vec(b[1] * a, b[2] * a, b[3] * a)
	elseif type(b) == "number" then
		return vec(a[1] * b, a[2] * b, a[3] * b)
	end

	return vec(a[1] * b[1], a[2] * b[2], a[3] * b[3])
end)
vmt.__div = arith("div", function(a, b) return vec(a[1] / b, a[2] / b, a[3] / b) end)
vmt.__unm = arith("unm", function(a) return vec(-a[1], -a[2], -a[3]) end)

local sqrt = math.sqrt

Vector3 = setmetatable({}, {
	__call = function(_, x, y, z)
		if M.counting then
			counts["Vector3()"] = (counts["Vector3()"] or 0) + 1
		end

		return vec(x, y, z)
	end,
})

local V = Vector3

V.zero = native("Vector3.zero", function() return vec(0, 0, 0) end)
V.up = native("Vector3.up", function() return vec(0, 0, 1) end)
V.forward = native("Vector3.forward", function() return vec(0, 1, 0) end)
V.right = native("Vector3.right", function() return vec(1, 0, 0) end)
V.to_elements = native("Vector3.to_elements", function(v) return v[1], v[2], v[3] end)
V.from_array = native("Vector3.from_array", function(a) return vec(a[1], a[2], a[3]) end)
V.to_array = native("Vector3.to_array", function(v) return { v[1], v[2], v[3] } end)
V.x = native("Vector3.x", function(v) return v[1] end)
V.y = native("Vector3.y", function(v) return v[2] end)
V.z = native("Vector3.z", function(v) return v[3] end)
V.set_x = native("Vector3.set_x", function(v, x) rawset(v, 1, x) end)
V.set_y = native("Vector3.set_y", function(v, y) rawset(v, 2, y) end)
V.set_z = native("Vector3.set_z", function(v, z) rawset(v, 3, z) end)
V.copy = native("Vector3.copy", function(v) return vec(v[1], v[2], v[3]) end)
V.flat = native("Vector3.flat", function(v) return vec(v[1], v[2], 0) end)
V.dot = native("Vector3.dot", function(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end)
V.cross = native("Vector3.cross", function(a, b)
	return vec(a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1])
end)
V.length = native("Vector3.length", function(v) return sqrt(v[1] * v[1] + v[2] * v[2] + v[3] * v[3]) end)
V.length_squared = native("Vector3.length_squared", function(v) return v[1] * v[1] + v[2] * v[2] + v[3] * v[3] end)
V.distance = native("Vector3.distance", function(a, b)
	local dx, dy, dz = a[1] - b[1], a[2] - b[2], a[3] - b[3]
	return sqrt(dx * dx + dy * dy + dz * dz)
end)
V.distance_squared = native("Vector3.distance_squared", function(a, b)
	local dx, dy, dz = a[1] - b[1], a[2] - b[2], a[3] - b[3]
	return dx * dx + dy * dy + dz * dz
end)
V.normalize = native("Vector3.normalize", function(v)
	local l = sqrt(v[1] * v[1] + v[2] * v[2] + v[3] * v[3])
	if l < 1e-9 then return vec(0, 0, 0) end
	return vec(v[1] / l, v[2] / l, v[3] / l)
end)
V.lerp = native("Vector3.lerp", function(a, b, t)
	return vec(a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t)
end)
V.max = native("Vector3.max", function(a, b) return vec(math.max(a[1], b[1]), math.max(a[2], b[2]), math.max(a[3], b[3])) end)
V.min = native("Vector3.min", function(a, b) return vec(math.min(a[1], b[1]), math.min(a[2], b[2]), math.min(a[3], b[3])) end)
V.equal = native("Vector3.equal", function(a, b) return a[1] == b[1] and a[2] == b[2] and a[3] == b[3] end)
V.is_valid = native("Vector3.is_valid", function() return true end)

Vector2 = native("Vector2()", function(x, y) return vec(x, y, 0) end)

local boxmt = {}
boxmt.__index = boxmt

function boxmt.unbox(box)
	if M.counting then counts["Vector3Box.unbox"] = (counts["Vector3Box.unbox"] or 0) + 1 end
	return vec(box[1], box[2], box[3])
end

function boxmt.store(box, x, y, z)
	if M.counting then counts["Vector3Box.store"] = (counts["Vector3Box.store"] or 0) + 1 end
	if type(x) == "table" then
		box[1], box[2], box[3] = x[1], x[2], x[3]
	else
		box[1], box[2], box[3] = x, y, z
	end
end

Vector3Box = setmetatable({
	unbox = boxmt.unbox,
	store = boxmt.store,
}, {
	-- The constructor's own store is part of the one call: its count is taken back. Without a value
	-- nothing is stored, as for the box the world markers' element makes for every unit marker it
	-- adds (scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:113).
	__call = function(_, x, y, z)
		if M.counting then counts["Vector3Box()"] = (counts["Vector3Box()"] or 0) + 1 end
		local box = setmetatable({ 0, 0, 0 }, boxmt)
		if x then
			boxmt.store(box, x, y, z)
			if M.counting then counts["Vector3Box.store"] = counts["Vector3Box.store"] - 1 end
		end
		return box
	end,
})

Color = native("Color()", function(a, r, g, b) return { a or 255, r or 255, g or 255, b or 255 } end)

local qmt = {}
local function quat(yaw, pitch) return setmetatable({ yaw = yaw, pitch = pitch or 0 }, qmt) end

M.quat = quat

-- The camera is yaw plus pitch; axes in world space (z up).
local function axes(q)
	local cy, sy, cp, sp = math.cos(q.yaw), math.sin(q.yaw), math.cos(q.pitch), math.sin(q.pitch)
	local f = { cy * cp, sy * cp, sp }
	local r = { sy, -cy, 0 }
	local u = { -cy * sp, -sy * sp, cp }
	return f, r, u
end

M.axes = axes

Quaternion = {
	forward = native("Quaternion.forward", function(q) local f = axes(q) return vec(f[1], f[2], f[3]) end),
	right = native("Quaternion.right", function(q) local _, r = axes(q) return vec(r[1], r[2], r[3]) end),
	up = native("Quaternion.up", function(q) local _, _, u = axes(q) return vec(u[1], u[2], u[3]) end),
	identity = native("Quaternion.identity", function() return quat(0, 0) end),
	look = native("Quaternion.look", function(d)
		return quat(math.atan2(d[2], d[1]), math.atan2(d[3], sqrt(d[1] * d[1] + d[2] * d[2])))
	end),
	axis_angle = native("Quaternion.axis_angle", function(_, a) return quat(a, 0) end),
	multiply = native("Quaternion.multiply", function(a, b) return quat(a.yaw + b.yaw, a.pitch + b.pitch) end),
}

QuaternionBox = setmetatable({}, { __call = function(_, q) return { unbox = function() return q end, store = function() end } end })

Matrix4x4 = {
	right = native("Matrix4x4.right", function(m) local _, r = axes(m.q) return vec(r[1], r[2], r[3]) end),
	up = native("Matrix4x4.up", function(m) local _, _, u = axes(m.q) return vec(u[1], u[2], u[3]) end),
	forward = native("Matrix4x4.forward", function(m) local f = axes(m.q) return vec(f[1], f[2], f[3]) end),
	translation = native("Matrix4x4.translation", function(m) return vec(m.p[1], m.p[2], m.p[3]) end),
}

-- Camera -----------------------------------------------------------------------------------------
-- A pinhole camera with a 90 degree horizontal field of view on a 1920x1080 screen. y grows upwards
-- in the engine's screen space (world markers read world_to_screen like this).
M.screen_w, M.screen_h = 1920, 1080

local function project(cam, p)
	local f, r, u = axes(cam.rot)
	local dx, dy, dz = p[1] - cam.pos[1], p[2] - cam.pos[2], p[3] - cam.pos[3]
	local depth = dx * f[1] + dy * f[2] + dz * f[3]
	local right = dx * r[1] + dy * r[2] + dz * r[3]
	local up = dx * u[1] + dy * u[2] + dz * u[3]
	local half_w, half_h = M.screen_w * 0.5, M.screen_h * 0.5
	local d = depth > 1e-4 and depth or 1e-4
	return half_w + half_w * right / d, half_h + half_w * up / d, depth
end

M.project = project

Camera = {
	local_position = native("Camera.local_position", function(c) return vec(c.pos[1], c.pos[2], c.pos[3]) end),
	world_position = native("Camera.world_position", function(c) return vec(c.pos[1], c.pos[2], c.pos[3]) end),
	local_rotation = native("Camera.local_rotation", function(c) return c.rot end),
	world_rotation = native("Camera.world_rotation", function(c) return c.rot end),
	local_pose = native("Camera.local_pose", function(c) return { q = c.rot, p = c.pos } end),
	world_pose = native("Camera.world_pose", function(c) return { q = c.rot, p = c.pos } end),
	world_to_screen = native("Camera.world_to_screen", function(c, p)
		local x, y, depth = project(c, p)
		return vec(x, y, 0), depth
	end),
	inside_frustum = native("Camera.inside_frustum", function(c, p)
		local x, y, depth = project(c, p)
		return (depth > 0.1 and x >= 0 and x <= M.screen_w and y >= 0 and y <= M.screen_h) and 1 or -1
	end),
	vertical_fov = native("Camera.vertical_fov", function() return 1.0 end),
	-- The near plane inside_frustum above tests against.
	near_range = native("Camera.near_range", function() return 0.1 end),
}

-- Units ------------------------------------------------------------------------------------------
Unit = {
	alive = native("Unit.alive", function(u) return not u.destroyed end),
	has_node = native("Unit.has_node", function(u, name) return u.nodes[name] ~= nil end),
	node = native("Unit.node", function(u, name) return assert(u.nodes[name], "no node " .. tostring(name)) end),
	world_position = native("Unit.world_position", function(u, node)
		assert(not u.destroyed, "Unit.world_position on a destroyed unit")
		local h = u.node_heights[node or 1] or 0
		return vec(u.x, u.y, u.z + h)
	end),
	local_position = native("Unit.local_position", function(u) return vec(u.x, u.y, u.z) end),
	world_rotation = native("Unit.world_rotation", function(u) return quat(u.yaw or 0, 0) end),
	local_rotation = native("Unit.local_rotation", function(u) return quat(u.yaw or 0, 0) end),
	world_pose = native("Unit.world_pose", function(u) return { q = quat(u.yaw or 0, 0), p = { u.x, u.y, u.z } } end),
	get_data = native("Unit.get_data", function(u, k) return u.data and u.data[k] end),
	has_data = native("Unit.has_data", function(u, k) return u.data and u.data[k] ~= nil end),
	is_valid = native("Unit.is_valid", function(u) return not u.destroyed end),
	set_data = native("Unit.set_data", function() end),
	flow_event = native("Unit.flow_event", function() end),
	has_visibility_group = native("Unit.has_visibility_group", function() return false end),
	num_meshes = native("Unit.num_meshes", function() return 0 end),
	set_shader_pass_flag_for_meshes = native("Unit.set_shader_pass_flag_for_meshes", function() end),
	animation_event = native("Unit.animation_event", function() end),
	has_animation_event = native("Unit.has_animation_event", function() return false end),
	animation_find_variable = native("Unit.animation_find_variable", function() return nil end),
	world = native("Unit.world", function() return M.world end),
	box = native("Unit.box", function(u) return { q = quat(0, 0), p = { u.x, u.y, u.z } }, vec(0.5, 0.5, 1) end),
}

Actor = {
	unit = native("Actor.unit", function(a) return a.unit end),
}

-- Gui: every function is a counted no-op unless given here.
local function gui_table(prefix, overrides)
	return setmetatable(overrides or {}, {
		__index = function(t, k)
			local f = native(prefix .. "." .. k, function() return nil end)
			rawset(t, k, f)
			return f
		end,
	})
end

local text_extents = function(_, text, _, font_size)
	local w = #tostring(text) * (font_size or 20) * 0.5
	return vec(0, 0, 0), vec(w, font_size or 20, 0), vec(w, 0, 0)
end

Gui = gui_table("Gui", {
	scale_vector3 = native("Gui.scale_vector3", function(v, s)
		local x, y = v[1] * s, v[2] * s
		if x > 0 and x < 1 then x = 1 end
		if y > 0 and y < 1 then y = 1 end
		return vec(x, y, v[3])
	end),
	slug_text_extents = native("Gui.slug_text_extents", text_extents),
	text_extents = native("Gui.text_extents", text_extents),
	material = native("Gui.material", function() return {} end),
	VerticalAlignCenter = 1,
	VerticalAlignTop = 2,
	VerticalAlignBottom = 3,
	HorizontalAlignLeft = 4,
	HorizontalAlignCenter = 5,
	HorizontalAlignRight = 6,
	MultiLine = 8,
	Masked = 16,
	FormatDirectives = 32,
	Pixels = 64,
	ForceSuperSampling = 128,
	ClipLines = 256,
	-- A text's render flag with a render pass flag: UIRenderer.script_draw_text adds it to the font's
	-- flags with + (scripts/managers/ui/ui_renderer.lua:423-425), so it must be a number. The value is
	-- a stand-in that no other flag here has.
	RenderPass = 0x10000,
})

Gui2 = gui_table("Gui2", {
	slug_text_extents = native("Gui2.slug_text_extents", text_extents),
	slug_text_max_extents = native("Gui2.slug_text_max_extents", text_extents),
	rect = native("Gui2.rect", function() return nil end),
	bitmap = native("Gui2.bitmap", function() return nil end),
	bitmap_uv = native("Gui2.bitmap_uv", function() return nil end),
	slug_text = native("Gui2.slug_text", function() return nil end),
})

GuiMaterialFlag = setmetatable({}, { __index = function() return 0 end })
ResourceReferenceContext = {
	push = native("ResourceReferenceContext.push", function() end),
	pop = native("ResourceReferenceContext.pop", function() end),
}

local bit = require("bit")
bit_or = bit.bor

Script = {
	new_map = function() return {} end,
	new_array = function() return {} end,
	set_temp_count = function() end,
	temp_count = function() return 0, 0, 0 end,
}

World = setmetatable({}, { __index = function(t, k)
	local f = native("World." .. k, function() return nil end)
	rawset(t, k, f)
	return f
end })

-- Nothing blocks a line of sight in the benchmark world.
PhysicsWorld = setmetatable({ raycast = native("PhysicsWorld.raycast", function() return nil end) }, { __index = function(t, k)
	local f = native("PhysicsWorld." .. k, function() return nil end)
	rawset(t, k, f)
	return f
end })

WwiseWorld = setmetatable({}, { __index = function(t, k)
	local f = native("WwiseWorld." .. k, function() return nil end)
	rawset(t, k, f)
	return f
end })

Material = setmetatable({}, { __index = function(t, k)
	local f = native("Material." .. k, function() return nil end)
	rawset(t, k, f)
	return f
end })

Localize = native("Localize", function(key) return key end)

Application = {
	-- Every icon material is loaded.
	can_get_resource = native("Application.can_get_resource", function() return true end),
	time_since_launch = function() return M.now or 0 end,
	user_setting = function() return nil end,
	platform = function() return "win32" end,
}

RESOLUTION_LOOKUP = {
	width = M.screen_w,
	height = M.screen_h,
	scale = 1,
	inverse_scale = 1,
	x_scale = 1,
	y_scale = 1,
	res_w = M.screen_w,
	res_h = M.screen_h,
}

return M
