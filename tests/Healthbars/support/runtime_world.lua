-- Path R's whole HUD element in a small game, for HealthbarsRuntime.lua and
-- HudElementHealthbarsOverhead.lua. It builds on support/records_world.lua (enemies with host or
-- client health extensions, AttackReportManager's ring, shields) and adds what the runtime reads from
-- the game:
-- - Managers.state's game session, unit spawner, attack report manager, health system and game mode
--   manager, whose safe raycasts are answered at the start of the next frame (rays queued in a draw
--   are cast in the next game mode update, game_mode_manager.lua:95-148, 368-389);
-- - Managers.event as the game's EventManager dispatches (event_manager.lua:10-76) and Managers.ui;
-- - the engine functions the runtime gets from Healthbars.lua, either recording every call or, with
--   natives = "reusing", handing out tables from a ring so that nothing is allocated per frame;
-- - a UIHud that creates its elements as UIHud._add_element does (validation, the file, then
--   class:new(hud, draw_layer, scale); ui_hud.lua:249-268), loading the element's file again for
--   every HUD as DMF's io_dofile does, and updates, draws and destroys them as ui_hud.lua:339-498
--   does.
-- - Managers.state.extension's systems by name (`world.systems`, counted in `world.system_calls`): the
--   health system, the side system, whose side "heroes" lists the enemies as the game's Side does
--   (`world.enemies`, a unit from its spawn to its deletion, dead ones too, swap-removed; side.lua:148-195,
--   281-283), and the smart tag system, which gives a unit's tag ids (`world.tag_ids`; an untagged unit
--   has an empty list or, without the extension, nil; smart_tag_system.lua:482-487).
-- A pinhole camera at (0, 0, 2) looks along +y (1920 x 1080, 90 degrees across, as test_draw.lua's), until a
-- test turns it (RWorld:look) or gives the screen another size (RWorld:set_resolution);
-- enemies stand in front of it, their head node (7) 1.6 m up, except a unit in `world.headless`, which
-- has only its root (1); an index the unit has no node for is an error, as the engine's call is.

local RWorld = {}

local MOD_DIR = "Healthbars/scripts/mods/Healthbars/"
local HEAD_NODE = 7
local HEAD_HEIGHT = 1.6
local RING = 256
-- 90 degrees across at 16:9, as the vertical angle Camera.vertical_fov gives.
local DEFAULT_FOV = 2 * math.atan(540 / 960)

-- The point on the screen, in pixels, and the depth of a position. As this stand-in has always had it, a higher
-- point has the greater y.
local function project(world, camera, p)
	local rotation, pos, resolution = camera.rotation, camera.pos, world.natives.resolution
	local right, up, forward = rotation.right, rotation.up, rotation.forward
	local dx, dy, dz = p[1] - pos[1], p[2] - pos[2], p[3] - pos[3]
	local depth = forward[1] * dx + forward[2] * dy + forward[3] * dz

	return resolution.width * 0.5 + camera.focal * (right[1] * dx + right[2] * dy + right[3] * dz) / depth,
		resolution.height * 0.5 + camera.focal * (up[1] * dx + up[2] * dy + up[3] * dz) / depth, depth
end

-- Engine stand-ins that record every call (`world.counts` by name, `world.draws` with copies).
local function recording_natives(world)
	local G = world.G
	local counts = world.counts

	local function count(name)
		counts[name] = (counts[name] or 0) + 1
	end

	local function copy(v)
		return { v[1], v[2], v[3], v[4] }
	end

	local natives = {
		Gui2_rect = function(gui, position, size, options)
			count("Gui2.rect")
			world.draws[#world.draws + 1] = { kind = "rect", pos = copy(position), size = copy(size),
				color = copy(options.color) }
		end,
		Gui2_bitmap = function(gui, material, flags, position, size, options)
			count("Gui2.bitmap")
			world.draws[#world.draws + 1] = { kind = "bitmap", material = material, pos = copy(position),
				size = copy(size), color = copy(options.color) }
		end,
		Gui2_slug_text = function(gui, text, font, font_size, position, size, options)
			count("Gui2.slug_text")
			world.draws[#world.draws + 1] = { kind = "text", text = text, font_size = font_size, pos = copy(position),
				color = copy(options.color) }
		end,
		Color_create = function(a, r, g, b)
			count("Color.create")

			return { a, r, g, b }
		end,
		Vector3 = function(x, y, z)
			count("Vector3")

			return { x, y, z }
		end,
		Unit_world_position = function(unit, node)
			count("Unit.world_position")
			assert(G.ALIVE[unit], "Unit.world_position on a unit that is not ALIVE")
			assert(node == 1 or node == HEAD_NODE and not world.headless[unit],
				"Unit.world_position with a node the unit has not")

			local p = world.positions[unit]

			return { p[1], p[2], p[3] + (node == HEAD_NODE and HEAD_HEIGHT or 0) }
		end,
		Unit_has_node = function(unit, name)
			count("Unit.has_node")
			assert(G.ALIVE[unit], "Unit.has_node on a unit that is not ALIVE")

			return name == "j_head" and not world.headless[unit]
		end,
		Camera_local_position = function(camera)
			count("Camera.local_position")

			return { camera.pos[1], camera.pos[2], camera.pos[3] }
		end,
		Quaternion_forward = function(rotation)
			count("Quaternion.forward")

			return copy(rotation.forward)
		end,
		Quaternion_right = function(rotation)
			count("Quaternion.right")

			return copy(rotation.right)
		end,
		Quaternion_up = function(rotation)
			count("Quaternion.up")

			return copy(rotation.up)
		end,
		Camera_near_range = function(camera)
			count("Camera.near_range")

			return 0.1
		end,
		Camera_world_to_screen = function(camera, p)
			count("Camera.world_to_screen")

			local x, y = project(world, camera, p)

			return { x, y, 0 }
		end,
	}

	return natives, count
end

-- Engine stand-ins that hand out tables from a ring and record nothing.
local function reusing_natives(world)
	local ring = {}

	for i = 1, RING do
		ring[i] = { 0, 0, 0, 0 }
	end

	local next_slot = 0

	local function slot(a, b, c, d)
		next_slot = next_slot % RING + 1

		local v = ring[next_slot]

		v[1], v[2], v[3], v[4] = a, b, c, d

		return v
	end

	local positions = world.positions

	return {
		Gui2_rect = function()
			world.n_gui = world.n_gui + 1
		end,
		Gui2_bitmap = function()
			world.n_gui = world.n_gui + 1
		end,
		Gui2_slug_text = function()
			world.n_texts = world.n_texts + 1
		end,
		Color_create = slot,
		Vector3 = slot,
		Unit_world_position = function(unit, node)
			local p = positions[unit]

			return slot(p[1], p[2], p[3] + (node == HEAD_NODE and HEAD_HEIGHT or 0))
		end,
		Unit_has_node = function()
			return true
		end,
		Camera_local_position = function(camera)
			local pos = camera.pos

			return slot(pos[1], pos[2], pos[3])
		end,
		Quaternion_forward = function(rotation)
			local v = rotation.forward

			return slot(v[1], v[2], v[3])
		end,
		Quaternion_right = function(rotation)
			local v = rotation.right

			return slot(v[1], v[2], v[3])
		end,
		Quaternion_up = function(rotation)
			local v = rotation.up

			return slot(v[1], v[2], v[3])
		end,
		Camera_near_range = function()
			return 0.1
		end,
		Camera_world_to_screen = function(camera, p)
			local x, y = project(world, camera, p)

			return slot(x, y, 0)
		end,
	}, function() end
end

-- options (on top of records_world's: is_server, settings, features, los_policy, ring, logic, buffs):
--   natives   = "recording" (default) | "reusing"
--   game_mode = the game mode's name ("coop_complete_objective")
--   physics   = false: the game mode manager can make no raycast object
--   buffs_on_gameplay_time = true: the buff extensions keep the environment's gameplay time
--               (Env:set_gameplay_clock), as the game's buffs do (state_game.lua:383, 426-431): a
--               frame updates them at it and add_buff starts a buff at it
function RWorld.new(t, options)
	options = options or {}

	-- The bars are on unless a test says otherwise (Healthbars_data.lua's default).
	local settings = { show_bar = true }

	for k, v in pairs(options.settings or {}) do
		settings[k] = v
	end

	local world_options = {}

	for k, v in pairs(options) do
		world_options[k] = v
	end

	world_options.settings = settings

	local World = dofile(t.root .. "tests/Healthbars/support/records_world.lua")
	local w = World.new(t, world_options)

	setmetatable(RWorld, { __index = World })
	RWorld.__index = RWorld
	setmetatable(w, RWorld)

	-- records_world's own records are not used: the runtime builds its own at the first attach.
	World.detach(w)
	w.st = false

	local env = w.env
	local G = env.G

	w.counts = {}
	w.draws = {}
	w.n_gui = 0
	w.n_texts = 0
	w.positions = {}
	w.headless = {}
	w.unit_features = {}
	w.health_map = {}
	w.blocked = {}
	w.camera = {
		pos = { 0, 0, 2 },
		rotation = { right = { 1, 0, 0 }, up = { 0, 0, 1 }, forward = { 0, 1, 0 } },
		fov = DEFAULT_FOV,
		-- Pixels per unit of tangent: half the height by the tangent of half the vertical angle.
		focal = 960,
	}
	w.enemies = {}
	w.tag_ids = {}
	w.system_calls = {}
	w.game_mode_name = options.game_mode or "coop_complete_objective"
	w.buffs_on_gameplay_time = options.buffs_on_gameplay_time == true
	w.Sight = env:load(MOD_DIR .. "HealthbarsSight.lua")
	w.Cover = env:load(MOD_DIR .. "HealthbarsCover.lua")
	w.Draw = env:load(MOD_DIR .. "HealthbarsDraw.lua")
	w.Runtime = env:load(MOD_DIR .. "HealthbarsRuntime.lua")
	w.natives_calls = 0

	-- Managers.event, as EventManager.register, unregister and trigger (event_manager.lua:10-76).
	local events = {}
	local event_manager = { events = events }

	function event_manager:register(object, event_name, callback_name)
		events[event_name] = events[event_name] or {}
		events[event_name][object] = callback_name
	end

	function event_manager:unregister(object, event_name)
		local listeners = events[event_name]

		if listeners then
			listeners[object] = nil

			if next(listeners) == nil then
				events[event_name] = nil
			end
		end
	end

	function event_manager:trigger(event_name, ...)
		local listeners = events[event_name]

		if listeners then
			for object, callback_name in pairs(listeners) do
				object[callback_name](object, ...)
			end
		end
	end

	-- The number of objects registered for an event.
	function event_manager:count(event_name)
		local n = 0

		for _ in pairs(events[event_name] or {}) do
			n = n + 1
		end

		return n
	end

	w.event_manager = event_manager

	-- GameModeManager's safe raycasts (game_mode_manager.lua:95-118): queued in fixed slots, answered
	-- by resolve_rays with the extra arguments in a buffer cleared after the call (lines 70-93). A
	-- unit in w.blocked has a wall in front of it.
	local slots = {}

	for i = 1, RING do
		slots[i] = { cb = false, e = false, gen = 0 }
	end

	local data = { false, false }
	local wall = { { nil, nil, nil, { unit = "wall" } } }
	local game_mode = { objects = 0, queued = 0, done = 0 }

	function game_mode:game_mode_name()
		return w.game_mode_name
	end

	function game_mode:create_safe_raycast_object(...)
		if options.physics == false then
			error("no physics world")
		end

		self.objects = self.objects + 1

		return { "raycast object", ... }
	end

	function game_mode:add_safe_raycast(_, _, _, _, cb, e, gen)
		self.queued = self.queued + 1

		local slot = slots[(self.queued - 1) % RING + 1]

		slot.cb, slot.e, slot.gen = cb, e, gen
	end

	function game_mode:resolve_rays()
		for i = self.done + 1, self.queued do
			local slot = slots[(i - 1) % RING + 1]
			local e = slot.e

			data[1], data[2] = e, slot.gen
			slot.cb(i, data, w.blocked[e.unit] and wall or nil)
			data[1], data[2] = nil, nil
		end

		self.done = self.queued
	end

	w.game_mode = game_mode
	w.session_manager.is_server = function()
		return w.is_server
	end

	local heroes = {
		relation_units = function(_, relation)
			return relation == "enemy" and w.enemies or nil
		end,
	}

	w.systems = {
		health_system = { _unit_to_extension_map = w.health_map },
		side_system = {
			get_side_from_name = function(_, name)
				return name == "heroes" and heroes or nil
			end,
		},
		smart_tag_system = {
			unit_tag_ids = function(_, unit)
				return w.tag_ids[unit]
			end,
		},
	}

	G.Managers.event = event_manager
	G.Managers.ui = {
		get_hud = function()
			return w.hud
		end,
	}
	G.Managers.state.game_session = w.session_manager
	G.Managers.state.unit_spawner = w.unit_spawner
	G.Managers.state.attack_report = w.attack_report
	G.Managers.state.game_mode = game_mode
	G.Managers.state.extension = {
		system = function(_, name)
			w.system_calls[name] = (w.system_calls[name] or 0) + 1

			return w.systems[name]
		end,
	}

	local natives, count = (options.natives == "reusing" and reusing_natives or recording_natives)(w)

	natives.Vector3_to_elements = function(v)
		count("Vector3.to_elements")

		return v[1], v[2], v[3]
	end
	natives.Unit_node = function()
		count("Unit.node")

		return HEAD_NODE
	end
	natives.Camera_local_rotation = function(camera)
		count("Camera.local_rotation")

		return camera.rotation
	end
	natives.Camera_vertical_fov = function(camera)
		count("Camera.vertical_fov")

		return camera.fov
	end
	natives.Camera_inside_frustum = function(camera, p)
		count("Camera.inside_frustum")

		local x, y, depth = project(w, camera, p)

		if depth <= 0.1 then
			return -1
		end

		local resolution = natives.resolution

		return (x >= 0 and x <= resolution.width and y >= 0 and y <= resolution.height) and 1 or -1
	end
	natives.Actor_unit = function(actor)
		return actor.unit
	end
	natives.has_extension = G.ScriptUnit.has_extension
	natives.game_object_field = w.deps.game_object_field
	natives.RENDER_PASS_LAYER = 64
	-- Gui.RenderPass and the font manager's data for the texts' font: one table, a path array and
	-- render flags that are not 0.
	natives.Gui_RenderPass = 0x10000
	w.font_data = { path = { "content/ui/fonts/proxima_nova_bold" }, render_flags = 3 }
	natives.font_data = function()
		return w.font_data
	end
	natives.bor = G.bit.bor
	natives.resolution = { scale = 1, inverse_scale = 1, width = 1920, height = 1080 }
	-- The environment's Localize (env.localize, "<unlocalized ...>" otherwise), counted.
	w.n_localize = 0
	natives.Localize = function(key)
		w.n_localize = w.n_localize + 1

		return G.Localize(key)
	end
	natives.new_array = w.deps.new_array
	natives.new_map = w.deps.new_map
	-- A status slot's text options (draw_stubs.lua's, Healthbars.lua's native written out).
	natives.status_text_options = dofile(t.root .. "tests/Healthbars/support/draw_stubs.lua").status_text_options
	w.natives = natives

	w.runtime = w.Runtime.new({
		mod = env.mod,
		Records = w.Records,
		Numbers = w.Numbers,
		Sight = w.Sight,
		Cover = w.Cover,
		Draw = w.Draw,
		HudHealthBarLogic = w.deps.HudHealthBarLogic,
		template = w.template,
		features_of = function(unit)
			local info = w.units[unit]

			return w.unit_features[unit], info and info.breed
		end,
		refresh_behavior = function()
			w.behavior_refreshes = (w.behavior_refreshes or 0) + 1
		end,
		natives = function()
			w.natives_calls = w.natives_calls + 1

			return natives
		end,
		warning = w.deps.warning,
		log_error = options.log_error,
		los_policy = options.los_policy,
	})
	env.mod._hb_runtime = w.runtime
	-- The element catches an error in its update and draw; a test that does not ask for one must not miss it.
	w.expects_errors = options.log_error ~= nil

	-- The HUD's renderer and render settings, as UIHud hands them to its elements.
	w.ui_renderer = { gui = "hud gui", alpha_multiplier = 1, color_intensity_multiplier = 1 }
	w.render_settings = { scale = 1, inverse_scale = 1, alpha_multiplier = 1, start_layer = 0 }

	return w
end

-- A player HUD (or, with params.renderer_name, a spectator HUD) is created with the element's
-- registration, as DMF injects it (custom_hud_elements.lua:90-111, 218-232); `element_settings`
-- replaces the runtime's. Returns the HUD and the element (nil when validation said no).
function RWorld:create_hud(params, element_settings)
	local world = self
	local hud = {
		_params = params or { peer_id = "me", local_player_id = 1 },
		_elements = {},
		_elements_array = {},
	}

	function hud:player_unit()
		return world.player
	end

	function hud:player_camera()
		return world.camera
	end

	function hud:element(name)
		return self._elements[name]
	end

	-- UIHud._add_element (ui_hud.lua:249-268); the file runs again each time, as DMF's io_dofile.
	function hud:add(definition)
		local validation_function = definition.validation_function

		if not validation_function or validation_function(self._params) then
			local class = world.env:load(definition.filename .. ".lua")
			local element = class:new(self, 0, world.render_settings.scale)

			self._elements[definition.class_name] = element
			self._elements_array[#self._elements_array + 1] = element

			return element
		end
	end

	-- UIHud.update and UIHud.draw for visible elements (ui_hud.lua:339-457).
	function hud:update(dt, t)
		for _, element in ipairs(self._elements_array) do
			if element.begin_update then
				element:begin_update(dt, t, world.ui_renderer, world.render_settings)
			end

			element:update(dt, t, world.ui_renderer, world.render_settings)

			if element.end_update then
				element:end_update(dt, t, world.ui_renderer, world.render_settings)
			end
		end
	end

	function hud:draw(dt, t)
		local render_settings = world.render_settings
		local saved_start_layer = render_settings.start_layer

		for _, element in ipairs(self._elements_array) do
			element:draw(dt, t, world.ui_renderer, render_settings)
		end

		render_settings.start_layer = saved_start_layer
	end

	-- UIHud.destroy (ui_hud.lua:482-498).
	function hud:destroy()
		for _, element in ipairs(self._elements_array) do
			element:destroy(world.ui_renderer)
		end

		self._elements_array = {}
		self._elements = {}
	end

	local element = hud:add(element_settings or self.runtime.element_settings)

	self.hud = hud
	self.element = element
	self.st = self.runtime.records or false
	self.event_manager:trigger("event_player_hud_created")

	return hud, element
end

function RWorld:destroy_hud()
	if self.hud then
		self.hud:destroy()
		self.hud = nil
		self.element = nil
	end
end

-- Turns the camera: `yaw` from +y towards -x and `pitch` upwards, in radians, and `fov`, the vertical angle of
-- view (as it was without one).
function RWorld:look(yaw, pitch, fov)
	local camera = self.camera
	local rotation = camera.rotation
	local right, up, forward = rotation.right, rotation.up, rotation.forward
	local sy, cy, sp, cp = math.sin(yaw), math.cos(yaw), math.sin(pitch), math.cos(pitch)

	right[1], right[2], right[3] = cy, sy, 0
	up[1], up[2], up[3] = sy * sp, -cy * sp, cp
	forward[1], forward[2], forward[3] = -sy * cp, cy * cp, sp
	camera.fov = fov or camera.fov
	camera.focal = self.natives.resolution.height * 0.5 / math.tan(camera.fov * 0.5)
end

-- Another screen, in pixels; the vertical angle of view stays.
function RWorld:set_resolution(width, height)
	local resolution, camera = self.natives.resolution, self.camera

	resolution.width, resolution.height = width, height
	camera.focal = height * 0.5 / math.tan(camera.fov * 0.5)
end

-- The side's list, as Side.add_relation_unit and remove_relation_unit keep it (side.lua:148-195).
local function list_enemy(self, unit)
	local enemies = self.enemies

	for i = 1, #enemies do
		if enemies[i] == unit then
			return
		end
	end

	enemies[#enemies + 1] = unit
end

local function unlist_enemy(self, unit)
	local enemies = self.enemies
	local n = #enemies

	for i = 1, n do
		if enemies[i] == unit then
			enemies[i] = enemies[n]
			enemies[n] = nil

			return
		end
	end
end

-- Puts a tag on the unit, or takes its tags away.
function RWorld:tag(unit, on)
	self.tag_ids[unit] = on and { 7 } or {}
end

-- records_world's attach and detach are a HUD's creation and destruction here.
function RWorld:attach()
	return self:create_hud()
end

function RWorld:detach()
	self:destroy_hud()
end

-- Spawns an enemy (records_world's spawn) at `options.position` (its feet) or a place in front of
-- the camera, adds it to the health system and to the side's list, and runs the health extension's init hook
-- through the runtime unless options.no_hook.
function RWorld:spawn(options)
	options = options or {}

	local hook = not options.no_hook
	local spawn_options = {}

	for k, v in pairs(options) do
		spawn_options[k] = v
	end

	spawn_options.no_hook = true

	local unit = getmetatable(RWorld).__index.spawn(self, spawn_options)
	local info = self.units[unit]
	local id = self.next_id

	self.health_map[unit] = info.extension
	self.unit_features[unit] = options.features or self.features
	self.positions[unit] = options.position or { ((id % 9) - 4) * 1.2, 6 + id % 13, 0 }
	list_enemy(self, unit)

	if hook then
		self.runtime.on_health_extension(unit, info.extension)
	end

	return unit
end

-- The unit dies: the host's kill triggers unit_died, then clears HEALTH_ALIVE
-- (health_extension.lua:232-246). options.strip and options.no_event as in records_world.
function RWorld:kill(unit, options)
	options = options or {}

	if options.strip or options.no_event then
		return getmetatable(RWorld).__index.kill(self, unit, options)
	end

	local info = self.units[unit]

	info.health.damage = info.health.max
	info.health.dead = true
	self.event_manager:trigger("unit_died", unit)
	self.G.HEALTH_ALIVE[unit] = nil
end

-- records_world's add_buff, at the time the buffs keep (options.buffs_on_gameplay_time).
function RWorld:add_buff(unit, name, count)
	self.buff_exts[unit]:add(name, self.buffs_on_gameplay_time and self.env:gameplay_time() or self.t, count)
end

function RWorld:remove_extension(unit)
	self.health_map[unit] = nil
	getmetatable(RWorld).__index.remove_extension(self, unit)
end

function RWorld:delete(unit)
	self.health_map[unit] = nil
	self.tag_ids[unit] = nil
	unlist_enemy(self, unit)
	getmetatable(RWorld).__index.delete(self, unit)
end

-- One frame: the rays queued before it are answered, then the HUD updates and draws.
function RWorld:frame(dt)
	dt = dt or 1 / 60

	local t = self.t + dt

	self.t = t
	-- The host's critical flag holds for the frame after its hit (records_world's hit).
	self.n_frames = self.n_frames + 1
	-- Managers.time:time("gameplay"), and the buff extensions' update in the game's update (records_world).
	self.env.t = t

	local buff_t = self.buffs_on_gameplay_time and self.env:gameplay_time() or t

	for _, ext in pairs(self.buff_exts) do
		ext:update(buff_t)
	end

	self.game_mode:resolve_rays()

	local hud = self.hud

	if hud then
		hud:update(dt, t)
		hud:draw(dt, t)
	end

	if not self.expects_errors and self.runtime.n_failures > 0 then
		error("the element stopped after an error: see env.calls", 0)
	end
end

-- Clears the recorded engine calls.
function RWorld:clear_counts()
	for name in pairs(self.counts) do
		self.counts[name] = nil
	end

	for i = #self.draws, 1, -1 do
		self.draws[i] = nil
	end
end

return RWorld
