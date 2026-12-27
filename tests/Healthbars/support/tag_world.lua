-- Enemy tags for the tests: the game's own HudElementWorldMarkers with its three enemy tag templates,
-- UIWidget's draw, UIPasses, SmartTag, the tag templates of every class and SmartTagSystem's layout of
-- several tags on one enemy, in the HUD of a boss_world.lua world. Healthbars' hooks on the element
-- run as DMF runs them. Like the boss world it needs a copy of the game's source.
--
-- TagWorld.attach(world) makes the element in the world's own HUD and returns the tag world:
--   tags:tag(unit, name)   a tag from the game's template (enemy_over_here, enemy_over_here_veteran,
--                          enemy_companion_target, servo_skull_enemy_companion_target,
--                          dauntless_enemy_companion_target), with the data the tagging element gives
--                          its marker (hud_element_smart_tagging.lua:1105-1157). Its marker is
--                          tag.marker, and `tag.shown` what the last frame drew for it.
--   tags:untag(tag)        the tag ends; the next one of the enemy becomes the first.
--   tags:frame(dt)         the element's update and draw at the world's time.
--   tags:new_element()     a new element, as in a new HUD, in which the game brings no tag back.
--   tags.place[unit]       where a unit stands: { x, y, z }, { 10, 0, 0 } by default. The camera stands
--                          at the origin and looks along x.
--   tags.materials         materials made for a pass (UIRenderer.create_material), which the game never
--                          frees for a marker.
--
-- `shown` is a list of the passes drawn, in their order: { kind = "texture", "arrow" or "text", value =
-- material or text, x, y, z, w, h, color = { a, r, g, b }, alpha }. x and y are the middle of the
-- picture, z is its layer in the widget (the game gives each marker's widget layers of its own).
--
-- Stand-ins: the engine (scripts/bench/healthbars/natives.lua, loaded into a table of its own), the
-- renderer, the fonts, the scenegraph and what the tag files need from elsewhere, which no test reads.

local TagWorld = {}

TagWorld.__index = TagWorld

local WORLD_MARKERS = "scripts/ui/hud/elements/world_markers/"
local SMART_TAG = "scripts/extension_systems/smart_tag/"

TagWorld.ENEMY_TAGS = { "enemy_over_here", "enemy_over_here_veteran", "enemy_companion_target",
	"servo_skull_enemy_companion_target", "dauntless_enemy_companion_target" }

-- Anything: reads, calls and concatenations give it again.
local anything = setmetatable({}, {})

do
	local mt = getmetatable(anything)
	local same = function()
		return anything
	end

	mt.__index, mt.__call, mt.__concat, mt.__unm, mt.__add, mt.__mul = same, same, same, same, same, same
end

-- The game's files that run here. Every other require gives the boss world's module, else anything.
local GAME_FILES = {
	["scripts/managers/ui/ui_widget"] = true,
	["scripts/managers/ui/ui_passes"] = true,
	["scripts/utilities/ui/colors"] = true,
	[WORLD_MARKERS .. "hud_element_world_markers"] = true,
	[WORLD_MARKERS .. "hud_element_world_markers_settings"] = true,
	[SMART_TAG .. "smart_tag"] = true,
	[SMART_TAG .. "smart_tag_system"] = true,
	["scripts/settings/smart_tag/smart_tag_settings"] = true,
	["scripts/settings/smart_tag/double_tag_templates"] = true,
	["scripts/settings/smart_tag/double_tag/adamant_double_tag_templates"] = true,
	["scripts/settings/smart_tag/double_tag/cryptic_double_tag_templates"] = true,
	["scripts/settings/smart_tag/double_tag/dauntless_double_tag_templates"] = true,
}

-- The globals of the game's files here: the engine's stand-ins, then the boss world's globals.
local function game_globals(tags)
	local world, G = tags.world, tags.world.G
	local natives = setmetatable({}, { __index = _G })

	setfenv(assert(loadfile(world.t.root .. "scripts/bench/healthbars/natives.lua")), natives)()

	local E = {}

	for _, name in ipairs({ "Vector3", "Vector2", "Vector3Box", "Quaternion", "Matrix4x4", "Camera", "Gui",
		"GuiMaterialFlag", "ResourceReferenceContext", "Material" }) do
		E[name] = natives[name]
	end

	E.camera = { pos = { 0, 0, 0 }, rot = natives.Quaternion.identity() }
	E.GameParameters = {}
	E.callback = function(object, name)
		return function(...)
			return object[name](object, ...)
		end
	end
	E.Application = {
		time_since_launch = function()
			return world.now
		end,
	}
	E.Unit = {
		has_node = function()
			return true
		end,
		node = function()
			return 7
		end,
		world_position = function(unit)
			local p = tags.place[unit] or { 10, 0, 0 }

			return E.Vector3(p[1], p[2], p[3])
		end,
	}
	E.math = {}

	for name, fn in pairs(G.math) do
		E.math[name] = fn
	end

	-- scripts/foundation/utilities/table.lua:35-54: a table that is there twice becomes two, as the size
	-- and the default size of a tag's icon do. The clone of support/env.lua keeps them one.
	local function clone(value)
		local result = {}

		for k, v in pairs(value) do
			result[k] = type(v) == "table" and clone(v) or v
		end

		return result
	end

	E.table = setmetatable({ clone = clone }, { __index = G.table })

	-- scripts/foundation/utilities/math.lua
	E.math.lerp = function(a, b, p)
		return a * (1 - p) + b * p
	end
	E.math.ease_out_exp = function(t)
		return t == 1 and 1 or 1 - 2 ^ (-10 * t)
	end

	return setmetatable(E, { __index = G })
end

-- What the renderer gets, in the list of the tag whose widget is being drawn.
local function renderer_module(tags)
	local function record(kind, value, position, x, y, w, h, color, ui_renderer)
		local shown = tags.drawing

		if shown then
			shown[#shown + 1] = { kind = kind, value = value, x = x, y = y, z = position[3] - tags.layer, w = w, h = h,
				color = { color[1], color[2], color[3], color[4] }, alpha = ui_renderer.render_settings.alpha_multiplier }
		end
	end

	return {
		create_material = function(_, value)
			tags.materials = tags.materials + 1

			return value
		end,
		destroy_material = function() end,
		script_draw_bitmap = function(ui_renderer, material, position, size, color)
			assert(type(material) == "string", "the engine stops the game over a missing material")
			record("texture", material, position, position[1] + size[1] * 0.5, position[2] + size[2] * 0.5, size[1],
				size[2], color, ui_renderer)
		end,
		draw_texture_rotated = function(ui_renderer, material, size, position, angle, _, color)
			record("arrow", material .. " " .. angle, position, position[1], position[2], size[1], size[2], color,
				ui_renderer)
		end,
		script_draw_text = function(ui_renderer, text, font_size, _, position, _, color)
			record("text", text, position, position[1], position[2], font_size, font_size, color, ui_renderer)
		end,
	}
end

local function load_game_files(tags)
	local world = tags.world
	local env, E = world.env, tags.E
	local loaded = {
		["scripts/managers/ui/ui_renderer"] = renderer_module(tags),
		["scripts/managers/ui/ui_fonts"] = { get_font_options_by_style = function() end },
		["scripts/managers/ui/ui_font_settings"] = { hud_body = { font_type = "proxima_nova_bold", font_size = 20 } },
		["scripts/managers/ui/ui_animation"] = {},
		["scripts/managers/input/input_device"] = { gamepad_active = false },
		["scripts/managers/ui/ui_scenegraph"] = {
			world_position = function()
				return { 0, 0, 0 }
			end,
			get_size = function()
				return 0, 0
			end,
			size_scaled = function()
				return { 1920, 1080 }
			end,
		},
		[WORLD_MARKERS .. "hud_element_world_markers_definitions"] = {
			widget_definitions = {},
			scenegraph_definition = { screen = { scale = "fit", size = { 1920, 1080 }, position = { 0, 0, 0 } } },
		},
	}

	-- The files of the tag system index what stands in for the rest of the game, so there every unknown
	-- global is anything too.
	local loose = setmetatable({}, {
		__index = function(_, key)
			local value = rawget(E, key)

			if value == nil then
				value = rawget(world.G, key)
			end

			return value == nil and anything or value
		end,
	})

	E.require = function(path)
		if loaded[path] == nil then
			local own = GAME_FILES[path] or path:find("templates/world_marker_template_unit_threat", 1, true)

			if own then
				local chunk = assert(loadfile(world.t.Env.game_source() .. path .. ".lua"))

				loaded[path] = setfenv(chunk, path:find("smart_tag", 1, true) and loose or E)() or true
			elseif env.modules[path] and not path:find("^scripts/settings") then
				loaded[path] = world.G.require(path)
			else
				loaded[path] = anything
			end
		end

		return loaded[path]
	end

	-- Of the game's world marker templates the three enemy tags'.
	local settings = E.require(WORLD_MARKERS .. "hud_element_world_markers_settings")
	local templates = {}

	for _, path in ipairs(settings.marker_templates) do
		if path:find("unit_threat", 1, true) then
			templates[#templates + 1] = path
		end
	end

	assert(#templates == 3, "tag_world: the game's enemy tag templates")
	settings.marker_templates = templates

	tags.UIWidget = E.require("scripts/managers/ui/ui_widget")
	tags.SmartTag = E.require(SMART_TAG .. "smart_tag")
	tags.SmartTagSystem = E.require(SMART_TAG .. "smart_tag_system")
	tags.templates = E.require("scripts/settings/smart_tag/smart_tag_settings").templates
	tags.Element = E.require(WORLD_MARKERS .. "hud_element_world_markers")
end

-- Healthbars' last hook of a kind on an element method, while the mod is enabled.
local function mod_hook(world, kind, method)
	local calls = world.env.calls

	if world.mod._enabled == false then
		return nil
	end

	for i = #calls, 1, -1 do
		local call = calls[i]

		if call.kind == kind and call.args[1] == "HudElementWorldMarkers" and call.args[2] == method then
			return call.args[3]
		end
	end
end

function TagWorld.attach(world)
	local tags = setmetatable({ world = world, place = {}, on_unit = {}, all = {}, materials = 0, n = 0 }, TagWorld)
	local G = world.G

	tags.E = game_globals(tags)
	G.Managers.state.game_mode.create_safe_raycast_object = function()
		return {}
	end
	G.Managers.state.player_unit_spawn = {
		owner = function()
			return "player"
		end,
	}
	-- No line of sight: the enemy tags don't ask for one.
	G.Managers.world = {
		has_world = function()
			return false
		end,
	}
	load_game_files(tags)

	local Element, UIWidget = tags.Element, tags.UIWidget

	-- hud_element_base.lua:46-54, with the widgets of the game's own passes.
	Element._create_widget = function(self, name, definition)
		local widget = UIWidget.init(name, definition)

		self._widgets_by_name[name] = widget

		return widget
	end

	local draw = UIWidget.draw

	UIWidget.draw = function(widget, ui_renderer)
		tags.drawing, tags.layer = {}, widget.offset[3]
		draw(widget, ui_renderer)

		for tag in pairs(tags.all) do
			if tag.marker and tag.marker.widget == widget then
				tag.shown = tags.drawing
			end
		end

		tags.drawing = nil
	end

	local add = Element.event_add_world_marker_unit

	Element.event_add_world_marker_unit = function(self, ...)
		local hook = mod_hook(world, "hook", "event_add_world_marker_unit")

		if hook then
			return hook(tags.add_marker or add, self, ...)
		end

		return add(self, ...)
	end
	tags.game_add_marker = add

	for _, method in ipairs({ "init", "destroy" }) do
		local original = Element[method]

		Element[method] = function(self, ...)
			original(self, ...)

			local hook = mod_hook(world, "hook_safe", method)

			if hook then
				hook(self, ...)
			end
		end
	end

	tags.renderer = { scale = 1, inverse_scale = 1, dt = 0, ui_scenegraph = {}, render_settings = {}, name = "hud" }
	tags:new_element()
	world.tags = tags

	return tags
end

function TagWorld:new_element()
	local world = self.world
	local hud, E = world.hud, self.E

	if self.element then
		self.element:destroy(self.renderer)
	end

	hud.player = function()
		return "player"
	end
	hud.player_camera = function()
		return E.camera
	end
	self.all, self.on_unit = {}, {}
	self.element = self.Element:new(hud, 0, 1)
	self.element._player_camera = E.camera
	hud._elements.HudElementWorldMarkers = self.element
end

-- The order of an enemy's tags, as SmartTagSystem lays them out when one comes or goes.
function TagWorld:lay_out(unit)
	local list = self.on_unit[unit]
	local ids, by_id = {}, {}

	for i = 1, #list do
		ids[i] = list[i].instance:id()
		by_id[ids[i]] = list[i].instance
	end

	self.SmartTagSystem._calculate_tag_ids_offsets({ _all_tags = by_id }, {
		tag_ids = function()
			return ids
		end,
	})
end

function TagWorld:tag(unit, name)
	local template = assert(self.templates[name or "enemy_over_here"], "tag_world: no tag template " .. tostring(name))

	self.n = self.n + 1

	local tag = { unit = unit }

	tag.instance = self.SmartTag:new(self.n, template, "player_unit", unit, nil, nil, false)
	tag.data = { spawned = false, tag_template = template, tag_instance = tag.instance, tag_id = self.n, player = "player",
		tagger_player = "player", is_my_tag = true }
	self.on_unit[unit] = self.on_unit[unit] or {}
	table.insert(self.on_unit[unit], tag)
	self.all[tag] = true
	self:lay_out(unit)
	self.world.G.Managers.event:trigger("add_world_marker_unit", template.marker_type, unit, function(id)
		tag.id = id
		tag.marker = self.element._markers_by_id[id]
	end, tag.data)

	return tag
end

function TagWorld:untag(tag)
	local list = self.on_unit[tag.unit]

	for i = #list, 1, -1 do
		if list[i] == tag then
			table.remove(list, i)
		end
	end

	self.all[tag] = nil
	self:lay_out(tag.unit)
	self.world.G.Managers.event:trigger("remove_world_marker", tag.id)
end

function TagWorld:frame(dt)
	local world = self.world

	dt = dt or 1 / 60

	for tag in pairs(self.all) do
		tag.shown = nil
	end

	self.renderer.dt = dt
	self.element:update(dt, world.now, self.renderer, self.renderer.render_settings, nil)
	self.element:draw(dt, world.now, self.renderer, self.renderer.render_settings, nil)
end

return TagWorld
