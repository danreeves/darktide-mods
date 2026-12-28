-- Path R's draw against the world-marker element's, call for call (part A of the R1 parity checks).
--
-- One side is the game's own HudElementWorldMarkers with Healthbars' marker template: the real
-- update (projection, line of sight off, the template's update function writing the bar's styles)
-- and the real draw (distance fade, layers, UIWidget.draw of the template's widget, UIPasses,
-- UIRenderer), read from a copy of the game's Lua source. The other side is HealthbarsDraw.lua with
-- records that carry the bar the template's update function wrote into each widget (the geometry,
-- the shield line, the alpha; test_r_parity.lua shows HealthbarsRecords.lua computes the same
-- values). Both draw from the same camera, with the stand-ins of natives.lua, and every Gui2 draw
-- call is captured.
--
-- A frame holds 40 markers. Their bars cycle through the health fractions 1, 0.999, 0.6, 0.004 and
-- 0, with and without a ghost 0.2 ahead, without a shield and with half or a full one, at line of
-- sight 1 or 0.4. Their places cycle through bars in view from 2 to 25 m (so the distance fade runs
-- from 1 to 0.1), at the 12.5 m and 25 m edges, just beyond 25 m, behind the camera, outside the view,
-- at the screen's edges, and on pixels where a pass lands less than a pixel right of or below the
-- screen's corner (the 1-px floor); every fourth frame has all of them in view, more than the 31
-- bars after which the layers stop growing. The last marker of every second frame has its bar off.
-- Each frame has its own render settings: the cells of HUD scale {1, 1.3333, 0.75} x render
-- settings' alpha {1, 0.5} x renderer alpha {1, 0.5} x colour intensity {none, 0.8} x pixel snap
-- {none, on} x render pass {none, "rp", "rp" with hdr} x start layer {0, 7} x material flags
-- {none, 4} x render pass flag {none, on}, one frame each (1,152 frames).
--
-- The call lists must be the same once the calls that cannot put a pixel on screen are left out,
-- on both sides: a rect or bitmap 0 wide or high, and a colour with alpha 0 (record.lua's rule).
-- Numbers are compared exactly. Which markers are in view must agree too.
--
-- With --texts it runs the texts instead (see "The texts" below): 432 frames of damage numbers,
-- with the render settings, RESOLUTION_LOOKUP's scale and the frame time varied, and the number
-- lists compared after the draw as well. The last line is then "parity-texts: ...".
--
-- With --grid it runs the DoT and debuff slots instead (see "The status grid" below): 300 frames
-- of markers whose status the template's own update polls from buff extensions and writes into
-- the widget, against Path R's draw of slot caches written from the same states. The last line is
-- then "parity-grid: ...".
--
-- The oracle's widgets have neither Sanctification's dark edge nor the setting Outlined numbers (issue 158):
-- --grid and --boss put both into the oracle's calls first (add_additions).
--
-- With --boss it runs a boss bar's indicators instead (see "The boss bars' indicators" below): the mod's
-- widget definition against the oracle's, both drawn by the game's own passes. The last line is then
-- "parity-boss: ...".
--
-- Usage: luajit -joff parity.lua <game source> <Healthbars folder> [frames] [--texts | --grid | --boss] [--oracle <file>]
--        [--width <percent>] [--outline <soft_shadow | full_edge>]
--   frames: the number of render-setting cells to run, from the first (default: all)
--   --oracle: the marker file whose template the world-marker element runs, and whose constants and
--     status engine Path R's draw is handed (default: the folder's HealthbarMarker.lua, while it
--     holds the world-marker template). It loads the folder's own HealthbarsStatus.lua and
--     HealthbarsLayout.lua through mod:io_dofile, as the mod's core does (HealthbarsCore.lua). With --texts
--     it runs with the tests' intended differences from it (tests/Healthbars/support/oracle_corrections.lua's
--     MARKER_LIST): damage numbers count down out of view too (the other, the fade's, changes nothing here:
--     the records take the marker's visibility).
--   --width: the healthbars' width (healthbar_width_scale, default 100): the marker file runs with its one
--     BAR_WIDTH that wide, and Path R's draw with the file's own template and the width as
--     HealthbarsRecords.lua hands it over (its span)
--   --outline: the setting Outlined numbers (outlined_numbers, default off), for --grid and --boss; numbers
--     may then differ by a millionth, as the additions are worked out from the drawn values
-- The last line is "parity: ..." with the counts; the exit code is 1 on any difference.
-- HealthbarMarker.lua below is 998ccc2's, the oracle the tests pass, frozen as
-- tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua.
local SOURCE_ROOT, MOD_ROOT = arg[1], arg[2]
local BENCH_DIR = arg[0]:match("^(.*)[/\\]") or "."
local TEXTS = false
local GRID = false
local BOSS = false
local MAX_FRAMES
local ORACLE
local WIDTH = 100
-- Layout.OUTLINE's values.
local OUTLINES = { soft_shadow = 1, full_edge = 2 }
local OUTLINE_NAME = "off"
local OUTLINE = 0
local BAD_ARGUMENT = false

do
	local i = 3

	while i <= #arg do
		if arg[i] == "--texts" then
			TEXTS = true
		elseif arg[i] == "--grid" then
			GRID = true
		elseif arg[i] == "--boss" then
			BOSS = true
		elseif arg[i] == "--oracle" then
			ORACLE = arg[i + 1]
			BAD_ARGUMENT = BAD_ARGUMENT or ORACLE == nil
			i = i + 1
		elseif arg[i] == "--outline" then
			i = i + 1
			OUTLINE_NAME = arg[i]
			OUTLINE = OUTLINES[OUTLINE_NAME]
			BAD_ARGUMENT = BAD_ARGUMENT or not OUTLINE
		elseif arg[i] == "--width" then
			WIDTH = tonumber(arg[i + 1])
			BAD_ARGUMENT = BAD_ARGUMENT or WIDTH == nil
			i = i + 1
		else
			MAX_FRAMES = tonumber(arg[i])
		end

		i = i + 1
	end
end

-- Only the slots have numbers to outline.
BAD_ARGUMENT = BAD_ARGUMENT or OUTLINE ~= 0 and not (GRID or BOSS)

if not SOURCE_ROOT or not MOD_ROOT or BAD_ARGUMENT then
	io.stderr:write("usage: luajit -joff parity.lua <game source> <Healthbars folder> [frames] [--texts | --grid | --boss] [--oracle <file>]" ..
		" [--width <percent>] [--outline <soft_shadow | full_edge>]\n")
	os.exit(1)
end

local SOURCE = SOURCE_ROOT:gsub("[/\\]+$", "") .. "/"
local MOD_DIR = MOD_ROOT:gsub("[/\\]+$", "") .. "/scripts/mods/Healthbars/"

package.path = SOURCE .. "?.lua;" .. BENCH_DIR .. "/?.lua;" .. package.path

local N = require("natives")

-- Capture ------------------------------------------------------------------------------------------
-- The draw functions are wrapped before the game's renderer keeps them (ui_renderer.lua:196-198).
local format, concat, sort = string.format, table.concat, table.sort
local capture = false

local function serialize(value)
	local kind = type(value)

	if kind == "number" then
		return format("%.17g", value)
	elseif kind == "table" then
		local keys = {}

		for key in pairs(value) do
			keys[#keys + 1] = key
		end

		sort(keys, function(a, b)
			return tostring(a) < tostring(b)
		end)

		local parts = {}

		for i = 1, #keys do
			parts[i] = tostring(keys[i]) .. "=" .. serialize(rawget(value, keys[i]))
		end

		return "{" .. concat(parts, ",") .. "}"
	end

	return tostring(value)
end

-- record.lua's rule plus a size of 0: such a call puts no pixel on screen.
local function invisible(name, ...)
	local size

	if name == "rect" then
		size = select(3, ...)
	elseif name == "bitmap" then
		size = select(5, ...)
	end

	if size and (size[1] == 0 or size[2] == 0) then
		return true
	end

	for i = 1, select("#", ...) do
		local argument = select(i, ...)

		if type(argument) == "table" then
			local color = rawget(argument, "color")

			if type(color) == "table" and color[1] == 0 then
				return true
			end
		end
	end

	return false
end

-- What Healthbars draws that the oracle's widgets do not (issue 158), put into the oracle's calls while
-- `additions` (the frame's render-setting cell) is on, from the oracle's own call:
--   Sanctification's icon has a dark edge before it: four copies in black, 0.75 units at the HUD scale but at
--   least 0.75 px towards each corner, one layer lower, at the square of the icon's alpha.
--   With Outlined numbers every slot's icon, and that edge, are a layer lower. Between the icon and the number
--   lie: with soft_shadow a black gradient_radial at the number's alpha, 0.6 of the font size per character
--   wide, 0.72 high and 14 units more in both directions, times 1.4, over the middle of the digits; with
--   full_edge four black copies of the number, moved as the icon's edge, and the number has no shadow itself.
-- On a boss bar the edges' alphas are not squared, and their measures follow a shrunk row.
local WREATH = "content/ui/materials/hud/interactions/icons/penances"
local SOFT = "content/ui/materials/masks/gradient_radial"
local CAP = "content/ui/materials/bars/simple/end"
local CORNERS = { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }
local additions = false

-- Whether two serialized calls are the same: exactly, or with Outlined numbers but for a millionth in a number.
local NUMBER = "%-?%d+%.?%d*e?[%+%-]?%d*"

local function same_call(a, b)
	if a == b then
		return true
	elseif OUTLINE == 0 or not a or not b or a:gsub(NUMBER, "#") ~= b:gsub(NUMBER, "#") then
		return false
	end

	local next_b = b:gmatch(NUMBER)

	for number in a:gmatch(NUMBER) do
		local other = next_b()

		if number ~= other then
			local x, y = tonumber(number), tonumber(other)

			if not (x and y and math.abs(x - y) <= 1e-6 * math.max(1, math.abs(x))) then
				return false
			end
		end
	end

	return true
end

local function with(options, changes)
	local copy = {}

	for key, value in pairs(options) do
		copy[key] = value
	end

	for key, value in pairs(changes) do
		copy[key] = value
	end

	return copy
end

local function add_call(name, ...)
	local parts = { name }

	for i = 1, select("#", ...) do
		parts[#parts + 1] = serialize((select(i, ...)))
	end

	capture[#capture + 1] = concat(parts, " ")
end

local function add_text(text, font, font_size, position, size, options)
	local x, y, z = rawget(position, 1), rawget(position, 2), rawget(position, 3)
	local w, h = rawget(size, 1), rawget(size, 2)
	local alpha = options.color[1]

	if OUTLINE == 2 then
		local d = math.max(0.03 * h, 0.75)
		local copy = with(options, { shadow = false, color = { BOSS and alpha or alpha * alpha / 255, 0, 0, 0 } })

		for _, corner in ipairs(CORNERS) do
			add_call("slug_text", text, font, font_size, { x + corner[1] * d, y + corner[2] * d, z - 1 }, size, copy)
		end

		rawset(options, "shadow", false)
	elseif OUTLINE == 1 then
		local text_w = #text * font_size * 0.6
		local pad = 14 * h / 25
		local box_w, box_h = 1.4 * (text_w + pad), 1.4 * (0.72 * font_size + pad)
		local middle_x, middle_y = x + w / 2, y + h / 2

		if rawget(options, "vertical_alignment") ~= Gui.VerticalAlignCenter then
			middle_x, middle_y = x + w - text_w / 2, y + h - 0.66 * font_size
		end

		-- A bitmap's flags and options from the text's, as a number may have no icon; a bitmap goes into
		-- the base render pass's HDR half when there is one (UIRenderer.script_draw_bitmap).
		local pass = rawget(options, "render_pass")

		add_call("bitmap", SOFT, options.material_flags, { middle_x - box_w / 2, middle_y - box_h / 2, z - 1 },
			{ box_w, box_h, 0 }, { color = { alpha, 0, 0, 0 },
				snap_pixel_positions = options.snap_pixel_positions, render_pass = pass and additions.pass == "rp_hdr" and pass .. "_hdr" or pass })
	end
end

local function add_additions(name, ...)
	if name == "slug_text" then
		local _, text, font, font_size, position, size, options = ...

		-- The slots' texts are the only ones with an alignment.
		if rawget(options, "horizontal_alignment") ~= nil then
			add_text(text, font, font_size, position, size, options)
		end
	elseif name == "bitmap" then
		local _, material, flags, position, size, options = ...

		if OUTLINE ~= 0 and material ~= CAP then
			rawset(position, 3, rawget(position, 3) - 1)
		end

		if material == WREATH then
			local x, y, z = rawget(position, 1), rawget(position, 2), rawget(position, 3)
			-- 0.03 of the icon: 0.75 units at 25, less in a boss bar's shrunk row.
			local d = BOSS and math.max(rawget(size, 1) * 0.03, 0.75) or math.max(0.75 * additions.scale, 0.75)
			local alpha = options.color[1]
			local edge = with(options, { color = { BOSS and alpha or alpha * alpha / 255, 0, 0, 0 } })

			for _, corner in ipairs(CORNERS) do
				add_call("bitmap", material, flags, { x + corner[1] * d, y + corner[2] * d, z - 1 }, size, edge)
			end
		end
	end
end

for _, name in ipairs({ "rect", "bitmap", "bitmap_uv", "slug_text" }) do
	local original = Gui2[name]

	rawset(Gui2, name, function(...)
		if capture and not invisible(name, ...) then
			if additions then
				add_additions(name, ...)
			end

			local parts = { name }

			for i = 2, select("#", ...) do
				parts[#parts + 1] = serialize((select(i, ...)))
			end

			capture[#capture + 1] = concat(parts, " ")
		end

		return original(...)
	end)
end

-- A render pass flag the material flags can show (natives.lua answers 0 for every flag).
rawset(GuiMaterialFlag, "GUI_RENDER_PASS_LAYER", 64)

-- Globals the game defines (as bench.lua) --------------------------------------------------------------
GameParameters = {}
BUILD = "release"
PLATFORM = "win32"
DEDICATED_SERVER = false
IS_WINDOWS = true
ALIVE = {}
HEALTH_ALIVE = {}
BLACKBOARDS = setmetatable({}, { __mode = "k" })
POSITION_LOOKUP = {}
Managers = {}

function fassert(c, ...) if not c then error(string.format(...), 2) end end
function ferror(...) error(string.format(...), 2) end
Log = setmetatable({}, { __index = function() return function() end end })
EngineOptimized = setmetatable({}, { __index = function() return function() end end })

require("table.clear")
require("scripts/foundation/utilities/class")
CLASS = setmetatable({}, { __index = function(_, k) return CLASSES[k] or class(k) end })
require("scripts/foundation/utilities/settings")
require("scripts/foundation/utilities/callback")
require("scripts/foundation/utilities/table")
require("scripts/foundation/utilities/math")
require("scripts/foundation/utilities/string")
require("scripts/foundation/utilities/color")

package.preload["scripts/managers/ui/ui_sequence_animator"] = function()
	return class("UISequenceAnimator")
end
package.preload["scripts/managers/input/input_device"] = function() return { gamepad_active = false } end
package.preload["scripts/managers/ui/ui_passes_testify"] = function() return nil end
-- The repository's test fixtures, for --grid: the buff templates the status indicators read and a
-- minion's buff extension built from them (tests/Healthbars/fixtures/buff_templates.lua,
-- tests/Healthbars/support/fake_buff_extension.lua).
local TESTS_DIR = BENCH_DIR .. "/../../../tests/Healthbars/"
local BUFF_FIXTURES = (GRID or BOSS) and dofile(TESTS_DIR .. "fixtures/buff_templates.lua") or false

-- No buff templates for the bars and the texts: the draws they compare show no DoT or debuff
-- indicator, so every status source is off. --grid reads the fixtures' templates.
package.preload["scripts/settings/buff/buff_templates"] = function()
	return BUFF_FIXTURES and BUFF_FIXTURES.templates or {}
end

local objects_by_id = {}

GameSession = {
	game_object_field = function(_, id, field)
		local object = objects_by_id[id]

		return object and object[field]
	end,
}

ScriptUnit = {
	has_extension = function(unit, system)
		return unit.extensions[system]
	end,
	extension = function(unit, system)
		return assert(unit.extensions[system], system)
	end,
}

Managers.event = { register = function() end, unregister = function() end, trigger = function() end }
Managers.state = {
	game_mode = { create_safe_raycast_object = function() return {} end, add_safe_raycast = function() end },
	game_session = { game_session = function() return "session" end, is_server = function() return true end },
	unit_spawner = { game_object_id = function(_, unit) return unit.go_id end },
	difficulty = { get_minion_max_health = function() return 1000 end },
}
-- No level world, so the world-marker element casts no ray and its line of sight stays as set.
Managers.world = { has_world = function() return false end }
Managers.localization = { localize = function(_, key) return key end, language = function() return "en" end }
-- One table per font, as the font manager keeps them: a path array, and render flags that are not 0
-- (UIFontSettings' MultiLine and FormatDirectives), so a flags value from the wrong source shows.
local font_data = {}

Managers.font = {
	data_by_type = function(_, font_type)
		local data = font_data[font_type]

		if not data then
			data = { path = { "content/ui/fonts/" .. tostring(font_type) }, render_flags = Gui.MultiLine + Gui.FormatDirectives }
			font_data[font_type] = data
		end

		return data
	end,
}
Managers.time = { time = function() return 0 end }

-- The game's HUD code -----------------------------------------------------------------------------
require("scripts/ui/hud/elements/hud_element_base")

local WorldMarkersSettings = require("scripts/ui/hud/elements/world_markers/hud_element_world_markers_settings")

WorldMarkersSettings.marker_templates = {}

local HudElementWorldMarkers = require("scripts/ui/hud/elements/world_markers/hud_element_world_markers")

-- The mod's stand-ins, the oracle's marker template and Path R's draw -----------------------------
local BREED_SHOWN = { name = "renegade_berzerker", display_name = "loc_breed_display_name_renegade_berzerker",
	tags = { minion = true, elite = true }, hit_zone_weakspot_types = {} }
local BREED_HIDDEN = { name = "chaos_poxwalker", display_name = "loc_breed_display_name_chaos_poxwalker",
	tags = { minion = true, horde = true }, hit_zone_weakspot_types = {} }

local function features(show_healthbar)
	return { enabled = true, show_healthbar = show_healthbar, show_damage_numbers = false, show_dps = false,
		show_info_label = false, info_label_content = "armour_type", show_dots = false, show_debuffs = false }
end

local settings = { show_bar = true, show_damage_numbers = false, show_dps = false, show_armour_type = false }
local mod = {
	_healthbar_breed_features = { [BREED_SHOWN.name] = features(true), [BREED_HIDDEN.name] = features(false) },
}

for _, name in ipairs({ "_custom_marker_units", "_last_hit_time", "_last_hit_weakspot", "_last_hit_was_critical",
	"_stagger_end_times", "_estimated_stagger_start_times", "_estimated_stagger_states" }) do
	mod[name] = setmetatable({}, { __mode = "k" })
end

function mod.get(_, id) return settings[id] end
function mod.localize(_, id) return id end
function mod.warning() end
function mod.info() end

-- DMF's io_dofile with a path under the mod's folder ("Healthbars/scripts/..."), as bench.lua maps it.
function mod.io_dofile(_, path)
	return dofile(MOD_ROOT:gsub("[/\\]+$", "") .. "/" .. path:match("^[^/]+/(.*)$") .. ".lua")
end

get_mod = function(name)
	return name == "Healthbars" and mod or nil
end

-- The oracle: the world-marker template (see --oracle). Without --oracle, the folder's own marker
-- file, while it holds the world-marker template (its update_function); a folder without it needs
-- --oracle.
local template
-- Path R's: the marker file's own with --width, else the same table.
local draw_template
local BAR_WIDTH = 120 * WIDTH / 100

do
	local path = ORACLE or MOD_DIR .. "HealthbarMarker.lua"
	local file = io.open(path, "rb")

	if file then
		local text = file:read("*a"):gsub("\r\n", "\n")

		file:close()

		if TEXTS and ORACLE then
			local ROOT = BENCH_DIR .. "/../../../"
			local Corrections = dofile(ROOT .. "tests/Healthbars/support/oracle_corrections.lua")

			text = Corrections.apply({ root = ROOT }, text, Corrections.MARKER_LIST)
		end

		template = assert(loadstring(text, "@" .. path))()
		draw_template = template

		if WIDTH ~= 100 then
			local wide, n = text:gsub("\nlocal BAR_WIDTH = 120\n", string.format("\nlocal BAR_WIDTH = %.17g\n", BAR_WIDTH))

			assert(n == 1, path .. ": the marker's BAR_WIDTH")

			local released = template

			template = assert(loadstring(wide, "@" .. path))()
			assert(template.get_bar_style().width == BAR_WIDTH and released.get_bar_style().width == 120)
			-- The rest is the running marker's: the status engine and the settings are one with it.
			draw_template = setmetatable({ size = released.size, get_bar_style = released.get_bar_style,
				get_text_style = released.get_text_style }, { __index = template })
		end
	end

	if type(template) ~= "table" or type(template.update_function) ~= "function" then
		error(path .. " holds no world-marker template" .. (ORACLE and "" or
			"; name the marker file to run as the oracle with --oracle <file>"))
	end
end

local Draw = dofile(MOD_DIR .. "HealthbarsDraw.lua")
local Numbers = dofile(MOD_DIR .. "HealthbarsNumbers.lua")
-- The records' own DPS report text (dps_text_of with HM's format).
local Records = dofile(MOD_DIR .. "HealthbarsRecords.lua")

Numbers.configure(template.damage_number_settings)

-- Healthbars.lua's status_text_options native, as it runs in the game: the text pass's style is
-- DefaultPassStyles.text with the slot's alignments merged over a clone, its options what
-- UIFonts.get_font_options_by_style gives for it, here from the game's own files.
local function status_text_options(horizontal, vertical)
	local style = table.clone(require("scripts/ui/default_pass_styles").text)
	local UIFonts = require("scripts/managers/ui/ui_fonts")

	style.text_horizontal_alignment = horizontal
	style.text_vertical_alignment = vertical

	return UIFonts.get_font_options_by_style(style, Script.new_map(16)), style
end

local number_pool = Numbers.new_pool(64)
local draw_state = Draw.new({
	template = draw_template,
	span = { W = BAR_WIDTH },
	Gui2_rect = Gui2.rect,
	Gui2_bitmap = Gui2.bitmap,
	Color_create = Color.create,
	Vector3 = Vector3,
	Vector3_to_elements = Vector3.to_elements,
	Unit_world_position = Unit.world_position,
	Unit_has_node = Unit.has_node,
	Unit_node = Unit.node,
	Camera_local_position = Camera.local_position,
	Camera_local_rotation = Camera.local_rotation,
	Quaternion_forward = Quaternion.forward,
	Camera_near_range = Camera.near_range,
	Camera_inside_frustum = Camera.inside_frustum,
	Camera_world_to_screen = Camera.world_to_screen,
	RENDER_PASS_LAYER = GuiMaterialFlag.GUI_RENDER_PASS_LAYER,
	bor = bit.bor,
	resolution = RESOLUTION_LOOKUP,
	new_array = function() return {} end,
	Gui2_slug_text = Gui2.slug_text,
	Gui_RenderPass = Gui.RenderPass,
	Numbers = Numbers,
	num_pool = number_pool,
	status_text_options = status_text_options,
})

Draw.attach_text(draw_state, Managers.font:data_by_type(template.get_text_style().font_type))

-- The scene ---------------------------------------------------------------------------------------
local MARKERS = 40
local HEAD_HEIGHT = 1.6
local camera = { pos = { 0, 0, 1.7 }, rot = N.quat(math.pi * 0.5, 0.05) }
local parent = {
	player = function() return { viewport_name = "player1" } end,
	player_camera = function() return camera end,
}
local world_markers = HudElementWorldMarkers:new(parent, 0, 1)

world_markers._player_camera = camera
world_markers._marker_templates[template.name] = template

-- One bar state: health fraction, ghost ahead of it, shield fraction (false: no shield), line of
-- sight.
local STATES = {}

for _, health in ipairs({ 1, 0.999, 0.6, 0.004, 0 }) do
	for _, ghost in ipairs({ 0, 0.2 }) do
		for _, shield in ipairs({ false, 0.5, 1 }) do
			for _, los in ipairs({ 1, 0.4 }) do
				STATES[#STATES + 1] = { health, math.min(1, health + ghost), shield, los }
			end
		end
	end
end

-- The template's bar logic in a state given by the frame (HudHealthBarLogic's interface).
local BarLogic = {}

BarLogic.__index = BarLogic

function BarLogic.update() end

function BarLogic.animated_health_fractions(self)
	return self.health, self.ghost, 1
end

local units, markers, entries = {}, {}, {}

for i = 1, MARKERS do
	local health = { damage = 0, max = 1000 }
	local unit = {
		x = 0, y = 10, z = 0, go_id = i, nodes = { j_head = 7 }, node_heights = { [1] = 0, [7] = HEAD_HEIGHT },
		extensions = {},
	}
	local breed = i == MARKERS and BREED_HIDDEN or BREED_SHOWN

	unit.extensions.unit_data_system = { breed = function() return breed end }
	unit.extensions.health_system = {
		-- A dead unit (the texts' dead markers) has left HEALTH_ALIVE and is no longer alive.
		is_alive = function() return not unit.dead end,
		damage_taken = function() return health.damage end,
		total_damage_taken = function() return health.damage end,
		max_health = function() return health.max end,
		-- The texts' labels: the last hit's owner and zone, set per frame (none in the bars' run).
		last_damaging_unit = function() return unit.last_unit end,
		last_hit_zone_name = function() return unit.zone end,
		was_hit_by_critical_hit_this_render_frame = function() return false end,
	}
	objects_by_id[i] = { shield_health = 0, shield_max_health = 100 }
	ALIVE[unit] = true
	HEALTH_ALIVE[unit] = true
	units[i] = unit
	world_markers:event_add_world_marker_unit(template.name, unit)
end

for i, marker in ipairs(world_markers._markers_by_type[template.name]) do
	marker.bar_logic = setmetatable({ health = 1, ghost = 1 }, BarLogic)
	markers[i] = marker
	-- A record as HealthbarsRecords.lua keeps it, with the fields HealthbarsDraw reads and writes.
	entries[i] = {
		unit = marker.unit, node = 0, vis = 0, alpha = 0, bar_on = false, w_h = 0, w_g = 0, off_g = 0, w_b = 0,
		off_b = 0, off_cap = 0, w_s = 0, in_view = false, ax = 0, ay = 0, az = 0, d2 = 0, state = 2,
		num_head = false, n_num = 0, num_next = false, dps_text = false, label = false,
	}
end

-- Where the anchor (head + 0.4) of marker j is in frame f: distance and angles from the camera's
-- forward axis (+y), cycling through places in view, at the edges of the distance fade and of
-- reach, behind, outside the view and at the screen's edges.
local function golden(n)
	return n * 0.6180339887 % 1
end

-- The world position that natives.lua's camera shows at pixel (X, Y), at `depth` ahead.
local function at_pixel(X, Y, depth)
	local f, r, u = N.axes(camera.rot)
	local half_w, half_h = N.screen_w * 0.5, N.screen_h * 0.5
	local right = (X - half_w) / half_w * depth
	local up = (Y - half_h) / half_w * depth
	local pos = camera.pos

	return pos[1] + f[1] * depth + r[1] * right + u[1] * up, pos[2] + f[2] * depth + r[2] * right + u[2] * up,
		pos[3] + f[3] * depth + r[3] * right + u[3] * up
end

local function place(f, j, scale)
	local kind = f % 4 == 0 and (f + j * 3) % 5 or (f + j * 3) % 12
	local u1, u2, u3 = golden(f * 17 + j), golden(f * 7 + j * 5 + 1), golden(f * 3 + j * 11 + 2)
	local distance, yaw, pitch

	if kind == 10 or kind == 11 then
		-- The fill's left edge and the bar's top (kind 10), or the end cap of an empty bar and its
		-- top (kind 11), less than a pixel into the screen: xb - 60 or xb - 66 and yb - 3 or yb - 9
		-- between 0 and 1 UI units.
		local x0, y0 = kind == 10 and 60 or 66, kind == 10 and 3 or 9
		local ax, ay, az = at_pixel((x0 + 0.05 + 0.9 * u2) * scale, (y0 + 0.05 + 0.9 * u3) * scale, 3 + 15 * u1)

		return ax, ay, az - template.position_offset[3] - HEAD_HEIGHT
	elseif kind <= 4 then
		distance, yaw, pitch = 2 + 22.99 * u1, (u2 - 0.5) * 1.4, (u3 - 0.5) * 0.6
	elseif kind == 5 then
		distance, yaw, pitch = ({ 12.5, 18.75, 25, 25.000001, 24.999999, 12.499999 })[f % 6 + 1], (u2 - 0.5) * 0.2, 0
	elseif kind == 6 then
		distance, yaw, pitch = 3 + 20 * u1, math.pi + (u2 - 0.5) * 2, 0
	elseif kind == 7 then
		distance, yaw, pitch = 3 + 20 * u1, (u2 < 0.5 and -1 or 1) * (0.9 + u3 * 0.5), 0
	elseif kind == 8 then
		-- Around the left and right screen edges (90 degrees across, edges at +-45 degrees).
		distance, yaw, pitch = 4 + 18 * u1, (u2 < 0.5 and -1 or 1) * (math.pi * 0.25 + (u3 - 0.5) * 0.02), 0
	else
		-- Around the top and bottom edges.
		distance, yaw, pitch = 4 + 18 * u1, (u2 - 0.5) * 0.5, (u3 < 0.5 and -1 or 1) * (0.51 + (u2 - 0.5) * 0.02)
	end

	-- The camera's yaw and pitch, plus the marker's.
	local cam_yaw, cam_pitch = camera.rot.yaw + yaw, camera.rot.pitch + pitch
	local ax = camera.pos[1] + distance * math.cos(cam_yaw) * math.cos(cam_pitch)
	local ay = camera.pos[2] + distance * math.sin(cam_yaw) * math.cos(cam_pitch)
	local az = camera.pos[3] + distance * math.sin(cam_pitch)

	return ax, ay, az - template.position_offset[3] - HEAD_HEIGHT
end

-- The texts --------------------------------------------------------------------------------------
-- With --texts: damage numbers and DPS reports, which the world markers draw in the logic pass,
-- before the bar (HealthbarMarker.lua:498-606, 712-730), and Path R in HealthbarsDraw.lua. The same
-- 40 markers, in roles fixed by their place in the list:
-- - 1 to 32 draw: a bar with 0 to 4 numbers, or (every fifth from the second) only numbers, 1 to 4,
--   with the bar off; the first carries 9, so a number's order reaches 8. When all of them are in
--   view the layers reach their cap;
-- - 33 and 34 are transparent records (window and fade over) with numbers, 35 a visible record with
--   its bar off and no number: neither draws anything;
-- - 36 to 40 are numbered candidates: transparent, alive, with numbers; Path R has them on its numc
--   list, not among its records.
-- The world markers count every marker in view for the layers, Path R only the records it draws, so
-- the markers that draw nothing come last.
--
-- Every frame each marker gets a new list of numbers, set before the update, which advances the numbers of a
-- transparent marker (HealthbarMarker.lua:1696-1706) and, with --oracle, of one out of view; Path R's entries get the same
-- lists through HealthbarsNumbers.lua, and its draw advances the numbers it doesn't draw.
-- A number's time is one of 0, 0.05, 0.19, 1, 1.99, 2.5, 2.999, 3 and 3.01 s, its expand time 0, 0.1, 0.2 or 0.25 s,
-- with or without an expand running and a shrink start, with a value of 7, 99, 100 or 2500, with or without a weak spot and a critical hit.
--
-- Markers 2 to 32 are dead in some frames, set before the update as its death branch left them
-- (HealthbarMarker.lua:1590-1640): their unit out of HEALTH_ALIVE, the damage at the max health, a
-- time from the first damage to the death of 0.5, 1, 1.0001 or 7.3 s and a baseline of 0, 250 or
-- 1000 (the DPS report's total, rate, and 0), and one of: the post-kill bar with a DPS report; the
-- report alone after the post-kill hide (applied before, or by the update in this frame), with no
-- numbers; the report's timer reaching 0 in this frame; the post-kill bar without a report. Path R's
-- record gets the report's text from HealthbarsRecords.lua (dps_text_of, HM's format) while the
-- report's timer runs.
--
-- The info label is on for markers 1 to 34 (35 has a breed with it off), in either mode, which
-- alternates every two frames: the drawing markers' breed (also the transparent and numbered
-- markers') has a flak armour body, super armour on the head and none named on the torso, which
-- localizes to "", and a name that cycles through one with a space, one Localize leaves
-- unlocalized and one it gives as ""; the text-only markers' breed always has a label, so a text-only
-- marker with no number still draws something. Every frame each unit's health extension names no
-- last hit (the marker keeps its last zone), a hit without a zone, on the head or on the torso.
-- Path R's record gets the label from HealthbarsRecords.lua (label_text, with its cache) for the
-- marker's breed, mode and zone after the update, as the records would.
--
-- Each frame has its own cell: RESOLUTION_LOOKUP.scale {1, 4 / 3, 2} x the game's HUD scale {100, 80, 50 %}
-- x renderer alpha {1, 0.5} x pixel snap {none, on} x render pass {none, "rp", "rp" with hdr} x
-- render pass flag {none, on} x start layer {0, 7} (432 frames); the render settings' alpha, colour
-- intensity and material flags alternate from frame to frame; RESOLUTION_LOOKUP.scale is set back to
-- 1 after each frame. The frame time, 1/144 to 1/30 s from a seeded generator, goes to the update,
-- to the element's draw (ui_renderer.dt, through UIRenderer.begin_pass) and to Path R's draw.
--
-- Below a HUD scale of 100 % Healthbars gives the texts more room than 998ccc2 did (scale_texts), so the oracle's markers,
-- which each have a copy of its template, get its two distances for the frame. At 80 and 50 % they are exact in floating point.
--
-- Compared: the call lists, in order; whether each marker Path R projects is in view (marker.draw
-- against in_view; it projects no other); and after the draw every marker's number list against Path R's, field by field.
local function run_texts()
	local dns = template.damage_number_settings
	local BREED_TEXT = { name = "chaos_ogryn_executor", display_name = "loc_breed_display_name_chaos_ogryn_executor",
		tags = { minion = true, elite = true }, hit_zone_weakspot_types = {}, armor_type = "berserker" }
	local BREED_EMPTY = { name = "cultist_mutant", display_name = "loc_breed_display_name_cultist_mutant",
		tags = { minion = true, special = true }, hit_zone_weakspot_types = {}, armor_type = "armored" }
	local breed_features = mod._healthbar_breed_features
	local NAMES = { "loc_breed_display_name_renegade_berzerker", "loc_breed_display_name_unknown",
		"loc_breed_display_name_empty" }
	local LOC = {
		loc_weapon_stats_display_armored = "Flak Armour",
		loc_weapon_stats_display_super_armor = "Carapace",
		loc_weapon_stats_display_unarmored = "",
		loc_weapon_stats_display_berzerker = "Maniac",
		loc_breed_display_name_renegade_berzerker = "Scab Rager",
		loc_breed_display_name_chaos_ogryn_executor = "Crusher",
		loc_breed_display_name_empty = "",
	}
	local LABELS = { "Flak Armour", "Carapace", "Maniac", "Scab Rager", "Crusher" }

	-- The game's Localize, which the template reads at every call.
	Localize = function(key)
		return LOC[key] or "<unlocalized " .. tostring(key) .. ">"
	end

	BREED_SHOWN.armor_type = "armored"
	BREED_SHOWN.hitzone_armor_override = { head = "super_armor", torso = "unarmored" }
	settings.show_damage_numbers = true
	settings.show_dps = true
	settings.show_armour_type = true
	breed_features[BREED_SHOWN.name].show_damage_numbers = true
	breed_features[BREED_SHOWN.name].show_dps = true
	breed_features[BREED_SHOWN.name].show_info_label = true
	breed_features[BREED_TEXT.name] = features(false)
	breed_features[BREED_TEXT.name].show_damage_numbers = true
	breed_features[BREED_TEXT.name].show_dps = true
	breed_features[BREED_TEXT.name].show_info_label = true
	breed_features[BREED_EMPTY.name] = features(false)
	breed_features[BREED_EMPTY.name].show_damage_numbers = true
	breed_features[BREED_EMPTY.name].show_dps = true

	-- The records' label texts.
	local label_state = Records.new({
		HudHealthBarLogic = {},
		template = template,
		cfg = {},
		dev = {},
		has_extension = ScriptUnit.has_extension,
		game_object_field = GameSession.game_object_field,
		new_array = function() return {} end,
		new_map = function() return {} end,
		Numbers = Numbers,
		draws_labels = true,
		Localize = function(key)
			return Localize(key)
		end,
	})
	local label_entry = { breed = false, features = false, zone = false }

	local DRAWS, TEXT_ONLY, TRANSPARENT, EMPTY, NUMBERED = 1, 2, 3, 4, 5
	local roles, recs, numc = {}, {}, {}

	for j = 1, MARKERS do
		local role = j <= 32 and (j % 5 == 2 and TEXT_ONLY or DRAWS) or j <= 34 and TRANSPARENT or j == 35 and EMPTY or
			NUMBERED

		roles[j] = role
		markers[j].widget.content.breed = role == TEXT_ONLY and BREED_TEXT or role == EMPTY and BREED_EMPTY or
			BREED_SHOWN

		if role == NUMBERED then
			entries[j].state = 1
			numc[#numc + 1] = entries[j]
		else
			recs[#recs + 1] = entries[j]
		end
	end

	local n_recs, n_numc = #recs, #numc
	local TIMES = { 0, 0.05, 0.19, 1, 1.99, 2.5, 2.999, 3.0, 3.01 }
	local ETIMES = { 0, 0.1, 0.2, 0.25 }
	local VALUES = { 7, 99, 100, 2500 }

	-- The k-th number (from the oldest) of marker j in frame f: each of its seven draws a step of a
	-- generator seeded by the three, so the choices are independent of each other.
	local seed = 0

	local function draw()
		seed = (seed * 1103515245 + 12345) % 2147483648

		return seed / 2147483648
	end

	local function pick(list)
		return list[math.floor(draw() * #list) + 1]
	end

	local function spec(f, j, k)
		seed = f * 7919 + j * 104729 + k * 1299709

		draw()

		local value, time, etime = pick(VALUES), pick(TIMES), pick(ETIMES)
		local expanding = draw() < 0.4
		local shrink = draw() < (expanding and 0.2 or 0.7)

		return value, time, etime, expanding, shrink, draw() < 0.3, draw() < 0.2
	end

	-- Whether marker j is dead in frame f, and how (see above).
	local ALIVE_NOW, REPORT, HIDDEN, ENDING, NO_REPORT = 0, 1, 2, 3, 4
	local ELAPSED = { 0.5, 1, 1.0001, 7.3 }
	local BASELINES = { 0, 250, 1000 }

	local function death_of(f, j)
		local role = roles[j]

		if j == 1 or role ~= DRAWS and role ~= TEXT_ONLY then
			return ALIVE_NOW
		end

		local k = (f * 3 + j) % 7

		if k <= 3 then
			return ALIVE_NOW
		elseif k == 4 then
			return REPORT
		elseif k == 5 then
			return HIDDEN
		end

		return f % 2 == 0 and ENDING or NO_REPORT
	end

	local function count_of(f, j)
		local role = roles[j]

		if death_of(f, j) == HIDDEN then
			return 0
		elseif j == 1 then
			return 9
		elseif role == DRAWS then
			return (f + j) % 5
		elseif role == TEXT_ONLY then
			-- None in some frames: the label still draws.
			return (f + j) % 4
		elseif role == EMPTY then
			return 0
		end

		return (f + j) % 3 + 1
	end

	local cells = {}

	for _, res_scale in ipairs({ 1, 4 / 3, 2 }) do
		for _, hud_scale in ipairs({ 1, 0.8, 0.5 }) do
			for _, renderer_alpha in ipairs({ 1, 0.5 }) do
				for _, snap in ipairs({ false, true }) do
					for _, pass in ipairs({ false, "rp", "rp_hdr" }) do
						for _, pass_flag in ipairs({ false, true }) do
							for _, start_layer in ipairs({ 0, 7 }) do
								cells[#cells + 1] = {
									res_scale = res_scale, scale = res_scale * hud_scale, renderer_alpha = renderer_alpha, snap = snap,
									pass = pass, pass_flag = pass_flag, start_layer = start_layer,
								}
							end
						end
					end
				end
			end
		end
	end

	local function describe(cell, f)
		return format("res_scale=%s scale=%s renderer_alpha=%s snap=%s pass=%s pass_flag=%s start_layer=%s frame=%d",
			tostring(cell.res_scale), tostring(cell.scale), tostring(cell.renderer_alpha), tostring(cell.snap),
			tostring(cell.pass), tostring(cell.pass_flag), tostring(cell.start_layer), f)
	end

	local input_service = setmetatable({}, { __index = function() return function() return false end end })
	local frames = MAX_FRAMES and math.min(MAX_FRAMES, #cells) or #cells
	local counts = {
		frames = 0, numbers = 0, crit = 0, weakspot = 0, expand = 0, shrink = 0, below_zero = 0, removal = 0, order8 = 0,
		text_only = 0, transparent_in_view = 0, out_of_view = 0, numbered = 0, numbered_out_of_view = 0, capped = 0, calls = 0,
		dps = 0, dps_total = 0, dps_alone = 0, dps_ended = 0, post_kill_bars = 0,
		labels = 0, labels_armour = 0, labels_name = 0, labels_super_armour = 0, labels_spaced = 0, labels_none = 0,
		labels_only = 0,
		differences = 0, view_differences = 0, list_differences = 0,
	}
	local reported = 0

	local function report(text)
		if reported < 20 then
			reported = reported + 1
			print(text)
		end
	end

	local rng = 20261216
	local t = 0
	local before = {}

	for f = 1, frames do
		local cell = cells[f]

		rng = rng * 16807 % 2147483647

		local dt = 1 / 144 + (1 / 30 - 1 / 144) * (rng / 2147483647)
		local ui_renderer = {
			name = "ui_hud_renderer",
			gui = { hud_gui = true },
			gui_retained = { hud_gui = true },
			ui_scenegraph_queue = {},
			alpha_multiplier = cell.renderer_alpha,
			color_intensity_multiplier = 1,
			base_render_pass = cell.pass and "rp" or nil,
			render_pass_flag = cell.pass_flag and "render_pass" or nil,
			scale = 1,
			inverse_scale = 1,
			dt = 0,
		}
		local render_settings = {
			scale = cell.scale,
			inverse_scale = 1 / cell.scale,
			alpha_multiplier = f % 2 == 0 and 0.5 or 1,
			color_intensity_multiplier = f % 3 == 0 and 0.8 or nil,
			snap_pixel_positions = cell.snap or nil,
			material_flags = f % 4 >= 2 and 4 or nil,
			hdr = cell.pass == "rp_hdr" or nil,
		}

		t = t + dt
		RESOLUTION_LOOKUP.scale = cell.res_scale
		world_markers._draw_layer = cell.start_layer
		-- The labels' modes and the drawing breed's name.
		breed_features[BREED_SHOWN.name].info_label_content = f % 4 < 2 and "armour_type" or "enemy_name"
		breed_features[BREED_TEXT.name].info_label_content = (f % 4 == 1 or f % 4 == 2) and "enemy_name" or
			"armour_type"
		BREED_SHOWN.display_name = NAMES[f % #NAMES + 1]

		-- The frame's bars, places, numbers and last hits.
		for j = 1, MARKERS do
			local marker = markers[j]
			local content = marker.widget.content
			local state = STATES[(f * MARKERS + j) % #STATES + 1]
			local unit = units[j]
			local role = roles[j]
			local e = entries[j]
			local marker_settings = marker.template.damage_number_settings

			marker_settings.x_offset_between_numbers = 38 * (cell.res_scale / cell.scale)
			marker_settings.has_taken_damage_timer_y_offset = 34 + 13.5 * (cell.res_scale / cell.scale - 1)
			marker.bar_logic.health = state[1]
			marker.bar_logic.ghost = state[2]
			content.line_of_sight_progress = state[4]

			-- An open window, or (transparent) none and no fade, and no shield, whose change would open
			-- the window (HealthbarMarker.lua:1364-1372).
			if role == TRANSPARENT or role == NUMBERED then
				content.visibility_delay = nil
				unit.extensions.shield_system = nil
			else
				content.visibility_delay = 5
				unit.extensions.shield_system = state[3] and {} or nil
				objects_by_id[j].shield_health = state[3] and state[3] * 100 or 0
			end

			content.fade_delay = nil
			unit.x, unit.y, unit.z = place(f, j, cell.scale)

			-- The last hit: none named (the marker keeps its zone), none with a zone, the head or the
			-- torso. The name the marker took at its creation goes, so it localizes the breed's of now.
			local hit = (f + 2 * j) % 4

			unit.last_unit = hit > 0 and "player" or nil
			unit.zone = hit == 2 and "head" or hit == 3 and "torso" or nil
			content.enemy_name_text = nil

			-- Alive, or dead as the update's death branch left it, its timers one dt above what they
			-- will be after this update.
			local death = death_of(f, j)

			if death == ALIVE_NOW then
				HEALTH_ALIVE[unit] = true
				unit.dead = false
				content.dead = nil
				content.remove_timer = nil
				content.post_kill_display_timer = nil
				content.dps_report_timer = nil
				content.post_kill_ui_visible = true
				content.damage_taken = 0
			else
				HEALTH_ALIVE[unit] = nil
				unit.dead = true
				content.dead = true
				content.remove_timer = 5
				content.damage_has_started = true
				content.damage_has_started_timer = ELAPSED[(f + j) % #ELAPSED + 1]
				content.damage_taken_at_enter = BASELINES[(f * 5 + j) % #BASELINES + 1]
				content.damage_taken = 1000
				-- The hide: applied in an earlier frame, or in every second frame by this update.
				content.post_kill_ui_visible = death ~= HIDDEN or f % 2 == 0
				content.post_kill_display_timer = death == HIDDEN and 0 or 2 + dt
				content.dps_report_timer = (death == REPORT or death == HIDDEN) and 1.5 + dt or death == ENDING and dt * 0.5 or
					0
			end

			local list = content.damage_numbers

			for k = #list, 1, -1 do
				list[k] = nil
			end

			Numbers.clear(number_pool, e)

			local n = count_of(f, j)

			for k = 1, n do
				local value, time, etime, expanding, shrink, ws, crit = spec(f, j, k)

				list[k] = {
					value = value, time = time, start_time = 0, duration = dns.duration, expand_time = etime,
					expand_duration = expanding and dns.expand_duration or nil,
					shrink_start_t = shrink and dns.duration - dns.shrink_duration or nil, hit_weakspot = ws,
					was_critical = crit,
				}
				-- A new number at the head of the list (a critical hit always makes one), then its state.
				Numbers.add(number_pool, e, value, 0, ws, true, 1e9)

				local node = e.num_head

				node.time, node.etime, node.expanding = time, etime, expanding
				node.shrink = shrink and Numbers.SHRINK_START or -1
				node.ws, node.crit = ws, crit
			end

			before[j] = n
		end

		world_markers:begin_update(dt, t, ui_renderer, render_settings, input_service)
		world_markers:update(dt, t, ui_renderer, render_settings, input_service)
		world_markers:end_update(dt, t, ui_renderer, render_settings, input_service)

		-- The records: the bar each widget got.
		for j = 1, MARKERS do
			local widget = markers[j].widget
			local style = widget.style
			local e = entries[j]

			e.alpha = widget.alpha_multiplier
			e.vis = widget.visible and 1 or 0
			e.bar_on = style.bar.visible == true
			e.fill_x = style.bar.offset[1]
			e.w_h = style.bar.size[1]
			e.w_g = style.ghost_bar.size[1]
			e.off_g = style.ghost_bar.offset[1]
			e.w_b = style.background.size[1]
			e.off_b = style.background.offset[1]
			e.off_cap = style.bar_end.offset[1]
			e.w_s = style.shield_bar.visible and style.shield_bar.size[1] or 0

			-- The DPS report while its timer runs, as the records make it.
			local content = widget.content
			local dps_timer = content.dps_report_timer

			if content.dead and dps_timer and dps_timer > 0 then
				e.dps_text = Records.dps_text_of(Records.format_dps, content.damage_has_started_timer,
					math.max(content.damage_taken - content.damage_taken_at_enter, 0))
			else
				e.dps_text = false
			end

			-- The label while it is on and no post-kill hide took it (the records' hide_post_kill, also
			-- when this update hid it after taking the flag), for the breed, mode and zone the update
			-- left.
			if content.healthbars_show_info_label == true and content.post_kill_ui_visible ~= false then
				local breed = content.breed

				label_entry.breed = breed
				label_entry.features = breed_features[breed.name]
				label_entry.zone = content.last_hit_zone_name or false
				e.label = Records.label_text(label_state, label_entry, false)
			else
				e.label = false
			end
		end

		local marker_calls = {}

		capture = marker_calls
		world_markers:draw(dt, t, ui_renderer, render_settings, input_service)

		local draw_calls = {}

		render_settings.start_layer = cell.start_layer
		capture = draw_calls
		Draw.draw(draw_state, recs, n_recs, camera, ui_renderer, render_settings, dt, true, numc, n_numc)
		capture = false
		RESOLUTION_LOOKUP.scale = 1
		counts.frames = counts.frames + 1

		-- Records drawn: past the 31st the layers stop growing.
		if draw_state.n_drawn > 31 then
			counts.capped = counts.capped + 1
		end
		counts.calls = counts.calls + #marker_calls

		local count = math.max(#marker_calls, #draw_calls)

		for i = 1, count do
			if marker_calls[i] ~= draw_calls[i] then
				counts.differences = counts.differences + 1
				report(format("frame %d (%s) call %d:\n  marker: %s\n  draw:   %s", f, describe(cell, f), i,
					tostring(marker_calls[i]), tostring(draw_calls[i])))

				break
			end
		end

		for i = 1, #marker_calls do
			local call = marker_calls[i]

			if call:sub(1, 10) == "slug_text " then
				local label = false

				for k = 1, #LABELS do
					if call:find(" " .. LABELS[k] .. " {", 1, true) then
						label = LABELS[k]
					end
				end

				if call:find(" DPS {", 1, true) then
					counts.dps = counts.dps + 1
				elseif label then
					counts.labels = counts.labels + 1
					counts.labels_name = counts.labels_name + ((label == "Scab Rager" or label == "Crusher") and 1 or 0)
					counts.labels_armour = counts.labels_armour +
						((label == "Scab Rager" or label == "Crusher") and 0 or 1)
					counts.labels_super_armour = counts.labels_super_armour + (label == "Carapace" and 1 or 0)
					counts.labels_spaced = counts.labels_spaced + (label:find(" ", 1, true) and 1 or 0)
				else
					counts.numbers = counts.numbers + 1
				end
			end
		end

		for j = 1, MARKERS do
			local marker = markers[j]
			local widget = marker.widget
			local e = entries[j]
			local role = roles[j]
			local n = before[j]
			-- Whether Path R projected it: a record with something to show. Never a candidate, nor a record for
			-- its numbers alone.
			local projected = role ~= NUMBERED and e.vis > 0 and (e.bar_on or n > 0 or e.dps_text or e.label)

			-- The labels on and drawn, or with no text.
			if marker.draw and widget.visible and widget.content.healthbars_show_info_label == true and
				widget.content.post_kill_ui_visible ~= false then
				if not e.label then
					counts.labels_none = counts.labels_none + 1
				elseif role == TEXT_ONLY and n == 0 and not e.dps_text then
					counts.labels_only = counts.labels_only + 1
				end
			end

			-- The death states drawn.
			if marker.draw and widget.visible then
				local death = death_of(f, j)

				if e.dps_text then
					counts.dps_total = counts.dps_total + (widget.content.damage_has_started_timer <= 1 and 1 or 0)
					counts.dps_alone = counts.dps_alone + (death == HIDDEN and 1 or 0)
				elseif death == ENDING then
					counts.dps_ended = counts.dps_ended + 1
				elseif death == NO_REPORT and e.bar_on then
					counts.post_kill_bars = counts.post_kill_bars + 1
				end
			end

			if e.in_view ~= (projected and marker.draw or false) then
				counts.view_differences = counts.view_differences + 1
				report(format("frame %d marker %d: in view %s, world marker drawn %s", f, j, tostring(e.in_view),
					tostring(marker.draw)))
			end

			-- Lists that only counted down out of view.
			if not marker.draw and n > 0 then
				counts.out_of_view = counts.out_of_view + 1
				counts.numbered_out_of_view = counts.numbered_out_of_view + (role == NUMBERED and 1 or 0)
			end

			-- The number states this frame reached in view.
			if marker.draw and n > 0 then
				local drawn = widget.visible

				if drawn and role == TEXT_ONLY then
					counts.text_only = counts.text_only + 1
				elseif role == TRANSPARENT then
					counts.transparent_in_view = counts.transparent_in_view + 1
				end

				if drawn and n >= 9 then
					counts.order8 = counts.order8 + 1
				end

				for k = 1, n do
					local _, time, _, expanding, shrink, ws, crit = spec(f, j, k)
					local removed = time >= dns.duration

					if drawn then
						counts.crit = counts.crit + (crit and 1 or 0)
						counts.weakspot = counts.weakspot + (ws and not crit and 1 or 0)
						counts.expand = counts.expand + ((expanding or crit) and 1 or 0)
					end

					if removed then
						counts.removal = counts.removal + 1
					end

					local now = removed and time or time + dt

					if not expanding and not crit and shrink and now > dns.duration - dns.shrink_duration then
						counts.shrink = counts.shrink + 1

						if now >= dns.duration then
							counts.below_zero = counts.below_zero + 1
						end
					end
				end
			end

			if role == NUMBERED and n > 0 then
				counts.numbered = counts.numbered + 1
			end

			-- The number lists after the draw: the marker's, oldest first, against Path R's, newest
			-- first.
			local list = widget.content.damage_numbers
			local node = e.num_head
			local same = #list == e.n_num

			for k = #list, 1, -1 do
				local dn = list[k]

				if not same or not node then
					same = false

					break
				end

				same = dn.value == node.value and dn.time == node.time and dn.expand_time == node.etime and
					(dn.expand_duration ~= nil) == node.expanding and (dn.shrink_start_t or -1) == node.shrink and
					dn.hit_weakspot == node.ws and dn.was_critical == node.crit

				node = node.next
			end

			if not same or node then
				counts.list_differences = counts.list_differences + 1
				report(format("frame %d (%s) marker %d: the number lists differ after the draw (%d against %d)", f,
					describe(cell, f), j, #list, e.n_num))
			end
		end
	end

	local text = format(
		"parity-texts: frames=%d numbers=%d crit=%d weakspot=%d expand=%d shrink=%d below_zero=%d removal=%d " ..
		"order8=%d text_only=%d transparent_in_view=%d out_of_view=%d numbered=%d numbered_out_of_view=%d capped_frames=%d " ..
		"dps=%d dps_total=%d dps_alone=%d dps_ended=%d post_kill_bars=%d labels=%d labels_armour=%d " ..
		"labels_name=%d labels_super_armour=%d labels_spaced=%d labels_none=%d labels_only=%d calls=%d " ..
		"differences=%d view_differences=%d list_differences=%d",
		counts.frames, counts.numbers, counts.crit, counts.weakspot, counts.expand, counts.shrink, counts.below_zero,
		counts.removal, counts.order8, counts.text_only, counts.transparent_in_view, counts.out_of_view, counts.numbered,
		counts.numbered_out_of_view, counts.capped, counts.dps, counts.dps_total, counts.dps_alone, counts.dps_ended,
		counts.post_kill_bars, counts.labels, counts.labels_armour, counts.labels_name, counts.labels_super_armour,
		counts.labels_spaced, counts.labels_none, counts.labels_only, counts.calls, counts.differences,
		counts.view_differences, counts.list_differences)

	print(text)
	os.exit((counts.differences == 0 and counts.view_differences == 0 and counts.list_differences == 0 and
		counts.numbers > 0 and counts.dps > 0 and counts.labels > 0) and 0 or 1)
end

if TEXTS then
	run_texts()
end

-- The status grid --------------------------------------------------------------------------------
-- With --grid: the DoT and debuff slots, which the world markers draw after the bar as the
-- widget's texture and text passes (HealthbarMarker.lua:806-857), and Path R after the record's bar
-- from its slot cache (HealthbarsDraw.lua's grid_slots). The same 40 markers, each with a buff
-- extension of its own (the test fixtures') and a role fixed by its place in the list, j:
-- - 1 to 32, (j - 1) % 8:
--   - 0: DoTs only, 1 to 6 kinds;
--   - 1: DoTs and debuffs, the info label's row on with an empty label (an unarmoured breed's armour
--     type localizes to ""), so the rows sit lower and no label is drawn;
--   - 2: nine debuffs on a gunner (armoured, so Brittleness applies, and a gun, so Weapon
--     Malfunction does): the eight debuffs of the buffs and Stagger from its end time; the ninth gets
--     no slot. DoTs in every second frame, so the debuffs take the row nearest the bar and the DoTs
--     the next;
--   - 3: the bar off: the slots alone;
--   - 4: debuffs with the info label drawn ("Flak Armour"), before the bar, as R2's texts;
--   - 5: debuffs only;
--   - 6: no buff;
--   - 7: DoTs and debuffs, dead in every second frame, in the post-kill time with its bar and slots;
-- - 33 to 36: DoTs and debuffs, dead, with a DPS report: in every second frame the post-kill hide
--   is applied by this update, which takes the bar and the slots and leaves the report; in the
--   others the post-kill time shows them all again;
-- - 37 to 40: DoTs and debuffs at line of sight 0 in every second frame (alpha 0, nothing drawn).
-- The world markers count every marker in view for the layers, Path R only the records it draws, so
-- the markers that draw nothing come last.
-- Each frame every buff extension is emptied and filled again, each kind with a number of stacks of
-- its own and, in some frames, a duration progress of 1, 0.5, 0.01 or 0 (Time (s): "0" at the end).
-- Every marker's poll timer is set just under the interval before each update, so that every
-- update polls and the template's writer writes the slots that changed; one update before the first
-- frame makes the markers' states. The icons are the mod's (Healthbars.lua's mod.textures), the
-- DoTs' colours too.
--
-- The display settings change with the frame, in four groups that cycle: the defaults; DoT numbers
-- only (no DoT icon, the number centred in the effect's colour) with fonts 10 and the percent
-- modes; fonts 24 with the time modes; DoT numbers only with fonts 14 and 24 and the icon-only
-- modes. Each change is a settings revision (template.on_settings_changed), so the slots are written
-- again.
--
-- The cells: HUD scale {1, 1.3333, 0.75} x render settings' alpha {1, 0.5} x renderer alpha
-- {1, 0.5} x colour intensity {none, 0.8} x pixel snap {none, on} x render pass {none, "rp", "rp"
-- with hdr} x start layer {0, 7} (288 frames), with the material flags and the render pass flag
-- alternating from frame to frame, then 12 frames at a HUD scale of 0.05, where the slots' places
-- and font sizes reach the 1-px floor. Line of sight 0 makes some markers transparent (alpha 0).
-- RESOLUTION_LOOKUP.scale is each cell's scale too, as below a HUD scale of 100 % the label and the rows above it sit
-- higher than 998ccc2's (--texts has the label's rule, test_texts.lua the rows').
--
-- Path R's record gets, after the update, the bar each widget got (as in the bars' run), the label
-- the records would give it (as in the texts' run), and a slot cache written by
-- HealthbarsLayout.lua's Layout.write_overhead from the marker's own status state, with the
-- template's settings revision and the label row the update chose (content.healthbars_show_info_label).
-- That the records' own polls give the same states is test_r_parity.lua's job.
--
-- Compared: the call lists, in order (texts, bar, then each slot's icon and text), and whether each
-- marker Path R projects is in view.
local function run_grid()
	local Status, Layout = template.get_status()

	-- HealthbarsCore.lua sets it from the setting, and hands the draw the texture once it is loaded.
	Layout.OUTLINE = OUTLINE
	draw_state.soft_shadow_material = function()
		return SOFT
	end
	local Fake = dofile(TESTS_DIR .. "support/fake_buff_extension.lua")
	local templates = BUFF_FIXTURES.templates
	local grid_geom = Layout.overhead_grid(template.size[1], template.size[2])
	local breed_features = mod._healthbar_breed_features
	local IS_DOT = Status.IS_DOT
	local LOC = {
		loc_weapon_stats_display_armored = "Flak Armour",
		loc_weapon_stats_display_unarmored = "",
	}

	Localize = function(key)
		return LOC[key] or "<unlocalized " .. tostring(key) .. ">"
	end

	local function breed(name, armor_type)
		return { name = name, display_name = "loc_breed_display_name_" .. name, tags = { minion = true, elite = true },
			hit_zone_weakspot_types = {}, armor_type = armor_type }
	end

	-- The roles' breeds, each with its features.
	local B_ARMOURED = breed("renegade_berzerker", "armored")
	local B_EMPTY = breed("cultist_berzerker", "unarmored")
	local B_GUNNER = breed("renegade_gunner", "armored")
	local B_NO_BAR = breed("renegade_executor", "armored")
	local B_LABEL = breed("chaos_ogryn_executor", "armored")
	local B_REPORT = breed("renegade_captain", "armored")

	local function grid_features(bar, label)
		local f = features(bar)

		f.show_dots = true
		f.show_debuffs = true
		f.show_info_label = label

		return f
	end

	breed_features[B_ARMOURED.name] = grid_features(true, false)
	breed_features[B_EMPTY.name] = grid_features(true, true)
	breed_features[B_GUNNER.name] = grid_features(true, false)
	breed_features[B_NO_BAR.name] = grid_features(false, false)
	breed_features[B_LABEL.name] = grid_features(true, true)
	breed_features[B_REPORT.name] = grid_features(true, false)
	breed_features[B_REPORT.name].show_dps = true

	-- The roles (7: no buff).
	local DOTS_ONLY, BOTH, NINE, NO_BAR, LABELLED, DEBUFFS_ONLY, DEAD, HIDDEN, TRANSPARENT = 1, 2, 3, 4, 5, 6, 8, 9, 10
	local BREED_OF = { B_ARMOURED, B_EMPTY, B_GUNNER, B_NO_BAR, B_LABEL, B_ARMOURED, B_ARMOURED, B_ARMOURED, B_REPORT,
		B_ARMOURED }

	-- Healthbars.lua's icons and the DoTs' colours (mod.textures, refresh_colors).
	mod.textures = {
		bleed = "content/ui/materials/icons/presets/preset_13",
		chordclaw_bleed = "content/ui/materials/icons/item_types/scars",
		burn = "content/ui/materials/icons/presets/preset_20",
		phosphor_burn = "content/ui/materials/icons/circumstances/havoc/havoc_mutator_rotten_armor",
		sanctification = "content/ui/materials/hud/interactions/icons/penances",
		warpfire = "content/ui/materials/icons/circumstances/havoc/havoc_mutator_ember",
		toxin = "content/ui/materials/icons/circumstances/havoc/havoc_mutator_nurgle",
		electrocuted = "content/ui/materials/icons/presets/preset_11",
		weapon_malfunction = "content/ui/materials/icons/circumstances/darkness_01",
		brittleness = "content/ui/materials/icons/presets/preset_04",
		stagger = "content/ui/materials/icons/throwables/hud/small/party_psyker",
		skullcrusher = "content/ui/materials/icons/presets/preset_05",
		thunderstrike = "content/ui/materials/icons/presets/preset_18",
		melee_damage_taken = "content/ui/materials/icons/presets/preset_01",
		damage_taken = "content/ui/materials/icons/presets/preset_14",
		empyric_shock = "content/ui/materials/icons/presets/preset_12",
	}
	mod.colors = {
		bleed = { 255, 255, 0, 0 },
		chordclaw_bleed = { 255, 255, 0, 0 },
		burn = { 255, 255, 102, 0 },
		phosphor_burn = { 255, 255, 130, 20 },
		sanctification = { 255, 196, 195, 108 },
		warpfire = { 255, 80, 160, 255 },
		toxin = { 255, 0, 255, 0 },
		electrocuted = { 255, 255, 235, 245 },
		weapon_malfunction = { 255, 255, 245, 80 },
	}
	-- The DoTs and the debuffs the buffs show, each with its stack cap here.
	local DOTS = { { "bleed", 16 }, { "bleed_long", 18 }, { "flamer_assault", 31 }, { "phosphor_burn", 1 },
		{ "holy", 20 }, { "warp_fire", 1 }, { "neurotoxin_interval_buff", 1 } }
	local DEBUFFS = { { "rending_debuff", 16 }, { "shock_effect", 1 }, { "minion_weapon_malfunction", 1 },
		{ "increase_damage_received_while_staggered", 8 }, { "increase_impact_received_while_staggered", 8 },
		{ "ogryn_staggering_damage_taken_increase", 1 }, { "increase_damage_taken", 1 },
		{ "psyker_force_staff_quick_attack_debuff", 5 } }
	local PROGRESS = { 1, 0.5, 0.01, 0 }
	-- The display settings of the four groups (unset: the template's default).
	local GROUPS = {
		{},
		{ dot_numbers_only = true, dot_text_font_size = 10, debuff_text_font_size = 10,
			brittleness_indicator_display = "stacks", skullcrusher_display = "percent",
			thunderstrike_display = "percent", empyric_shock_display = "percent",
			melee_damage_taken_display = "icon_text" },
		{ dot_text_font_size = 24, debuff_text_font_size = 24, chordclaw_bleed_display = "time",
			phosphor_burn_display = "time", brittleness_indicator_display = "time", skullcrusher_display = "time",
			thunderstrike_display = "time", empyric_shock_display = "time", bleed_display = "icon_only",
			sanctification_display = "time" },
		{ dot_numbers_only = true, dot_text_font_size = 14, debuff_text_font_size = 24, burn_display = "icon_only",
			toxin_display = "icon_only", brittleness_indicator_display = "icon_only",
			damage_taken_display = "icon_only",
			stagger_display = "icon_only", warpfire_color_option = "warpfire_color_option_five",
			sanctification_display = "icon_only" },
	}
	local GROUP_KEYS = {}

	for g = 1, #GROUPS do
		for key in pairs(GROUPS[g]) do
			GROUP_KEYS[key] = true
		end
	end

	for _, toggle in ipairs({ "bleed", "chordclaw_bleed", "burn", "phosphor_burn", "sanctification", "warpfire",
		"toxin", "brittleness_indicator", "electrocuted", "weapon_malfunction", "stagger", "skullcrusher",
		"thunderstrike", "melee_damage_taken", "damage_taken", "empyric_shock" }) do
		settings[toggle] = true
	end

	settings.show_armour_type = true
	settings.show_dps = true

	-- The records' label texts, as in the texts' run.
	local label_state = Records.new({
		HudHealthBarLogic = {},
		template = template,
		cfg = {},
		dev = {},
		has_extension = ScriptUnit.has_extension,
		game_object_field = GameSession.game_object_field,
		new_array = function() return {} end,
		new_map = function() return {} end,
		Numbers = Numbers,
		draws_labels = true,
		Localize = function(key)
			return Localize(key)
		end,
	})
	local label_entry = { breed = false, features = false, zone = false }
	local roles, exts = {}, {}

	for j = 1, MARKERS do
		roles[j] = j <= 32 and (j - 1) % 8 + 1 or j <= 36 and HIDDEN or TRANSPARENT
		exts[j] = Fake.new({ templates = templates })
		units[j].extensions.buff_system = exts[j]
		entries[j].grid = false
		entries[j].g_n = 0
	end

	local cells = {}

	for _, scale in ipairs({ 1, 1.3333, 0.75 }) do
		for _, rs_alpha in ipairs({ 1, 0.5 }) do
			for _, renderer_alpha in ipairs({ 1, 0.5 }) do
				for _, intensity in ipairs({ false, 0.8 }) do
					for _, snap in ipairs({ false, true }) do
						for _, pass in ipairs({ false, "rp", "rp_hdr" }) do
							for _, start_layer in ipairs({ 0, 7 }) do
								cells[#cells + 1] = {
									scale = scale, rs_alpha = rs_alpha, renderer_alpha = renderer_alpha,
									intensity = intensity, snap = snap, pass = pass, start_layer = start_layer,
								}
							end
						end
					end
				end
			end
		end
	end

	-- The 1-px floor: a HUD scale of 0.05, with the first cells' other values.
	for i = 1, 12 do
		local cell = {}

		for key, value in pairs(cells[i]) do
			cell[key] = value
		end

		cell.scale = 0.05
		cells[#cells + 1] = cell
	end

	local function describe(cell, f)
		return format("scale=%s alpha=%s/%s intensity=%s snap=%s pass=%s start_layer=%s frame=%d",
			tostring(cell.scale), tostring(cell.rs_alpha), tostring(cell.renderer_alpha), tostring(cell.intensity),
			tostring(cell.snap), tostring(cell.pass), tostring(cell.start_layer), f)
	end

	local input_service = setmetatable({}, { __index = function() return function() return false end end })
	local frames = MAX_FRAMES and math.min(MAX_FRAMES, #cells) or #cells
	local counts = {
		frames = 0, icons = 0, edges = 0, outlines = 0, texts = 0, centred = 0, numbers_only = 0, label_row = 0, labels = 0, two_rows = 0,
		ninth = 0, grid_only = 0, floor = 0, font_floor = 0, dead = 0, transparent = 0, capped = 0, calls = 0,
		differences = 0, view_differences = 0,
	}
	local reported = 0

	local function report(text)
		if reported < 20 then
			reported = reported + 1
			print(text)
		end
	end

	local DT = 1 / 60
	local t = 0
	local group = 0

	-- Frame 0 only updates: the markers make their states.
	for f = 0, frames do
		local cell = cells[f > 0 and f or 1]
		local ui_renderer = {
			name = "ui_hud_renderer",
			gui = { hud_gui = true },
			gui_retained = { hud_gui = true },
			ui_scenegraph_queue = {},
			alpha_multiplier = cell.renderer_alpha,
			color_intensity_multiplier = 1,
			base_render_pass = cell.pass and "rp" or nil,
			render_pass_flag = f % 2 == 1 and "render_pass" or nil,
			scale = 1,
			inverse_scale = 1,
			dt = 0,
		}
		local render_settings = {
			scale = cell.scale,
			inverse_scale = 1 / cell.scale,
			alpha_multiplier = cell.rs_alpha,
			color_intensity_multiplier = cell.intensity or nil,
			snap_pixel_positions = cell.snap or nil,
			material_flags = f % 4 >= 2 and 4 or nil,
			hdr = cell.pass == "rp_hdr" or nil,
		}

		t = t + DT
		world_markers._draw_layer = cell.start_layer

		-- The frame's display settings: a settings revision when the group changes.
		local g = (math.floor((f - 1) / 3)) % #GROUPS + 1

		if g ~= group then
			group = g

			for key in pairs(GROUP_KEYS) do
				settings[key] = GROUPS[g][key]
			end

			template.on_settings_changed()
		end

		for j = 1, MARKERS do
			local marker = markers[j]
			local content = marker.widget.content
			local state = STATES[(f * MARKERS + j) % #STATES + 1]
			local unit = units[j]
			local role = roles[j]
			local ext = exts[j]

			content.breed = BREED_OF[role]
			marker.bar_logic.health = state[1]
			marker.bar_logic.ghost = state[2]
			unit.extensions.shield_system = state[3] and {} or nil
			objects_by_id[j].shield_health = state[3] and state[3] * 100 or 0
			-- Line of sight 0: the widget is drawn at alpha 0.
			content.line_of_sight_progress = role == TRANSPARENT and f % 2 == 0 and 0 or state[4]
			content.visibility_delay = 5
			content.fade_delay = nil
			unit.x, unit.y, unit.z = place(f, j, cell.scale)

			-- Alive, or dead in the post-kill time (its timers one dt above what this update leaves),
			-- with the DPS report's, the hide applied by this update.
			if role == DEAD and f % 2 == 0 or role == HIDDEN then
				HEALTH_ALIVE[unit] = nil
				unit.dead = true
				content.dead = true
				content.remove_timer = 5
				content.damage_has_started = true
				content.damage_has_started_timer = 1
				content.damage_taken_at_enter = 0
				content.damage_taken = 1000
				content.post_kill_ui_visible = true
				content.post_kill_display_timer = role == HIDDEN and f % 2 == 0 and DT * 0.5 or 2 + DT
				content.dps_report_timer = role == HIDDEN and 1.5 + DT or 0
			else
				HEALTH_ALIVE[unit] = true
				unit.dead = false
				content.dead = nil
				content.remove_timer = nil
				content.post_kill_display_timer = nil
				content.dps_report_timer = nil
				content.post_kill_ui_visible = true
				content.damage_taken = 0
			end

			-- The buffs of this frame.
			ext:clear()

			local function add(list, k, every)
				local spec = list[k]
				local stacks = 1 + (f * 7 + j * 3 + k * 5) % spec[2]

				ext:add(spec[1], 0, stacks)

				if every and (f + j + k) % every == 0 then
					ext:set_progress(spec[1], PROGRESS[(f + k) % #PROGRESS + 1], 0)
				end
			end

			if role == DOTS_ONLY or role == BOTH or role == NINE and f % 2 == 0 or role == NO_BAR or role >= DEAD then
				local n = role == NINE and 2 or 1 + (f + j) % #DOTS

				for k = 1, n do
					add(DOTS, (f + j + k) % #DOTS + 1, 3)
				end
			end

			if role == NINE then
				for k = 1, #DEBUFFS do
					add(DEBUFFS, k, 4)
				end
			elseif role == BOTH or role == NO_BAR or role == LABELLED or role == DEBUFFS_ONLY or role >= DEAD then
				local n = 1 + (f * 3 + j) % 5

				for k = 1, n do
					add(DEBUFFS, (f + j * 2 + k) % #DEBUFFS + 1, 3)
				end
			end

			-- The keywords of the buffs added, as the minion's buff extension rebuilds them in its update
			-- (fake_buff_extension.lua).
			ext:rebuild_keywords()

			-- Stagger from the host's end time (HealthbarMarker.lua's _stagger_status; Managers.time
			-- answers 0).
			mod._stagger_end_times[unit] = role == NINE and 2.5 + (f % 3) or nil

			-- Every update polls.
			local status = marker.healthbars_status

			if status then
				status.timer = Status.POLL_INTERVAL - DT * 0.5
			end
		end

		world_markers:begin_update(DT, t, ui_renderer, render_settings, input_service)
		world_markers:update(DT, t, ui_renderer, render_settings, input_service)
		world_markers:end_update(DT, t, ui_renderer, render_settings, input_service)

		local revision = template.get_settings_revision()

		-- The records: the bar each widget got, the label, and the slots from the marker's state.
		for j = 1, MARKERS do
			local marker = markers[j]
			local widget = marker.widget
			local style = widget.style
			local content = widget.content
			local e = entries[j]

			e.alpha = widget.alpha_multiplier
			e.vis = widget.visible and 1 or 0
			e.bar_on = style.bar.visible == true
			e.fill_x = style.bar.offset[1]
			e.w_h = style.bar.size[1]
			e.w_g = style.ghost_bar.size[1]
			e.off_g = style.ghost_bar.offset[1]
			e.w_b = style.background.size[1]
			e.off_b = style.background.offset[1]
			e.off_cap = style.bar_end.offset[1]
			e.w_s = style.shield_bar.visible and style.shield_bar.size[1] or 0

			-- The DPS report while its timer runs, as the records make it.
			local dps_timer = content.dps_report_timer

			if content.dead and dps_timer and dps_timer > 0 then
				e.dps_text = Records.dps_text_of(Records.format_dps, content.damage_has_started_timer,
					math.max(content.damage_taken - content.damage_taken_at_enter, 0))
			else
				e.dps_text = false
			end

			if content.healthbars_show_info_label == true and content.post_kill_ui_visible ~= false then
				local b = content.breed

				label_entry.breed = b
				label_entry.features = breed_features[b.name]
				label_entry.zone = content.last_hit_zone_name or false
				e.label = Records.label_text(label_state, label_entry, false)
			else
				e.label = false
			end

			local status = marker.healthbars_status

			if status then
				if not e.grid and status.n > 0 then
					e.grid = Layout.new_overhead_cache()
				end

				e.g_n = Layout.write_overhead(e.grid, status, grid_geom, content.healthbars_show_info_label == true,
					revision)
			else
				e.g_n = 0
			end
		end

		if f > 0 then
			local marker_calls = {}

			RESOLUTION_LOOKUP.scale = cell.scale
			capture, additions = marker_calls, cell
			world_markers:draw(DT, t, ui_renderer, render_settings, input_service)
			additions = false

			local draw_calls = {}

			render_settings.start_layer = cell.start_layer
			capture = draw_calls
			Draw.draw(draw_state, entries, MARKERS, camera, ui_renderer, render_settings, DT, true, nil, 0, true)
			capture = false
			RESOLUTION_LOOKUP.scale = 1
			counts.frames = counts.frames + 1
			counts.calls = counts.calls + #marker_calls

			if draw_state.n_drawn > 31 then
				counts.capped = counts.capped + 1
			end

			local count = math.max(#marker_calls, #draw_calls)

			for i = 1, count do
				if not same_call(marker_calls[i], draw_calls[i]) then
					counts.differences = counts.differences + 1
					report(format("frame %d (%s) call %d:\n  marker: %s\n  draw:   %s", f, describe(cell, f), i,
						tostring(marker_calls[i]), tostring(draw_calls[i])))

					break
				end
			end

			-- The world markers' slot calls: icons (a bitmap other than the end cap) and texts (with the
			-- text pass's alignment keys), the centred ones, and the 1-px floor of a place or a font size.
			for i = 1, #marker_calls do
				local call = marker_calls[i]
				local slot_call = false

				if call:find("^bitmap .*,2=0,3=0,4=0}") and call:find(WREATH, 1, true) then
					counts.edges = counts.edges + 1
				elseif call:find(",2=0,3=0,4=0}", 1, true) and (call:find(SOFT, 1, true) or call:sub(1, 10) == "slug_text ") then
					counts.outlines = counts.outlines + 1
				elseif call:sub(1, 7) == "bitmap " and not call:find(template.get_bar_style().cap_material, 1, true) then
					counts.icons = counts.icons + 1
					slot_call = true
				elseif call:sub(1, 10) == "slug_text " and call:find("horizontal_alignment=", 1, true) then
					counts.texts = counts.texts + 1
					slot_call = true

					if call:find("vertical_alignment=" .. Gui.VerticalAlignCenter .. "}", 1, true) then
						counts.centred = counts.centred + 1
					end

					-- The font size, after the font's path array.
					if call:find("} 1 {1=", 1, true) then
						counts.font_floor = counts.font_floor + 1
					end
				end

				if slot_call and (call:find(" {1=1,", 1, true) or call:find(",2=1,3=", 1, true)) then
					counts.floor = counts.floor + 1
				end
			end

			for j = 1, MARKERS do
				local marker = markers[j]
				local widget = marker.widget
				local e = entries[j]
				local role = roles[j]
				local projected = e.vis > 0 and (e.bar_on or e.dps_text or e.label or e.g_n > 0)

				-- A transparent marker in view: nothing drawn by either.
				if role == TRANSPARENT and f % 2 == 0 and marker.draw then
					counts.transparent = counts.transparent + 1
				end

				if projected and marker.draw ~= e.in_view then
					counts.view_differences = counts.view_differences + 1
					report(format("frame %d marker %d: in view %s, world marker drawn %s", f, j, tostring(e.in_view),
						tostring(marker.draw)))
				end

				-- The slot states drawn this frame.
				if marker.draw and widget.visible and e.g_n > 0 and widget.alpha_multiplier > 0 then
					local cache = e.grid
					local status = marker.healthbars_status
					local two_rows, numbers_only = false, false

					for k = 1, e.g_n do
						local s = cache.slots[k]

						two_rows = two_rows or s.slot > 8
						numbers_only = numbers_only or s.txt and not s.mat
					end

					counts.two_rows = counts.two_rows + (two_rows and 1 or 0)
					counts.numbers_only = counts.numbers_only + (numbers_only and 1 or 0)
					counts.label_row = counts.label_row + (widget.content.healthbars_show_info_label == true and 1 or 0)
					counts.labels = counts.labels + (e.label and 1 or 0)
					counts.grid_only = counts.grid_only + (e.bar_on and 0 or 1)
					counts.dead = counts.dead + (widget.content.dead and 1 or 0)

					local debuffs = 0

					for k = 1, status.n do
						if not IS_DOT[status.list[k]] then
							debuffs = debuffs + 1
						end
					end

					counts.ninth = counts.ninth + (debuffs >= 9 and 1 or 0)
				end
			end
		end
	end

	local text = format(
		"parity-grid: frames=%d icons=%d edges=%d outlines=%d texts=%d centred=%d numbers_only=%d label_row=%d labels=%d two_rows=%d " ..
		"ninth=%d grid_only=%d dead=%d transparent=%d floor=%d font_floor=%d capped_frames=%d calls=%d " ..
		"differences=%d view_differences=%d",
		counts.frames, counts.icons, counts.edges, counts.outlines, counts.texts, counts.centred, counts.numbers_only, counts.label_row, counts.labels,
		counts.two_rows, counts.ninth, counts.grid_only, counts.dead, counts.transparent, counts.floor,
		counts.font_floor, counts.capped, counts.calls, counts.differences, counts.view_differences)

	print(text)
	os.exit((counts.differences == 0 and counts.view_differences == 0 and counts.icons > 0 and counts.texts > 0) and
		0 or 1)
end

if GRID then
	run_grid()
end

-- The render settings cells.
local CELLS = {}

for _, scale in ipairs({ 1, 1.3333, 0.75 }) do
	for _, rs_alpha in ipairs({ 1, 0.5 }) do
		for _, renderer_alpha in ipairs({ 1, 0.5 }) do
			for _, intensity in ipairs({ false, 0.8 }) do
				for _, snap in ipairs({ false, true }) do
					for _, pass in ipairs({ false, "rp", "rp_hdr" }) do
						for _, start_layer in ipairs({ 0, 7 }) do
							for _, flags in ipairs({ false, 4 }) do
								for _, pass_flag in ipairs({ false, true }) do
									CELLS[#CELLS + 1] = {
										scale = scale, rs_alpha = rs_alpha, renderer_alpha = renderer_alpha,
										intensity = intensity, snap = snap, pass = pass, start_layer = start_layer,
										flags = flags, pass_flag = pass_flag,
									}
								end
							end
						end
					end
				end
			end
		end
	end
end

local function describe(cell)
	return format("scale=%s alpha=%s/%s intensity=%s snap=%s pass=%s start_layer=%s flags=%s pass_flag=%s",
		tostring(cell.scale), tostring(cell.rs_alpha), tostring(cell.renderer_alpha), tostring(cell.intensity),
		tostring(cell.snap), tostring(cell.pass), tostring(cell.start_layer), tostring(cell.flags),
		tostring(cell.pass_flag))
end

-- The boss bars' indicators ----------------------------------------------------------------------
-- With --boss: a boss bar's indicator widget built from HealthbarsCore.lua's definition, which has a logic
-- pass for the wreath's dark edge and one for Outlined numbers, against one built from the oracle's
-- (998ccc2's). Both hold the same boss's status, written by the mod's own update, and both are drawn by the
-- game's UIWidget, UIPasses and UIRenderer. The only calls beyond the oracle's must be the additions (at the
-- icon's and the number's own alpha: the boss HUD does not fade). The order of the calls is not compared: the
-- layers decide what is over what, and they are.
local function run_boss()
	local Core = dofile(MOD_DIR .. "HealthbarsCore.lua")
	local Fake = dofile(TESTS_DIR .. "support/fake_buff_extension.lua")
	local UIRenderer = require("scripts/managers/ui/ui_renderer")
	local UIWidget = require("scripts/managers/ui/ui_widget")
	local ext = Fake.new({ templates = BUFF_FIXTURES.templates })
	local boss_breed = { name = "chaos_plague_ogryn", armor_type = "resistant", trigger_boss_health_bar_on_aggro = true }
	local unit = { extensions = { buff_system = ext } }
	local scenegraph = { health_bar = { world_position = { 640, 101, 3 }, size = { 640, 16 } } }
	local EFFECTS = { "holy", "bleed", "flamer_assault", "warp_fire", "bleed_long", "phosphor_burn", "increase_damage_taken",
		"shock_effect", "increase_damage_received_while_staggered", "increase_impact_received_while_staggered",
		"psyker_force_staff_quick_attack_debuff", "ogryn_staggering_damage_taken_increase", "rending_debuff" }
	local sides = {}

	ALIVE[unit] = true
	settings.show_vanilla_boss_bar_indicators = true
	settings.outlined_numbers = OUTLINE_NAME
	mod.textures = setmetatable({ sanctification = WREATH }, { __index = function(_, id) return "icon_" .. id end })
	mod.colors = setmetatable({}, { __index = function() return { 255, 196, 195, 108 } end })

	for _, toggle in ipairs({ "bleed", "chordclaw_bleed", "burn", "phosphor_burn", "sanctification", "warpfire",
		"toxin", "brittleness_indicator", "electrocuted", "weapon_malfunction", "stagger", "skullcrusher",
		"thunderstrike", "melee_damage_taken", "damage_taken", "empyric_shock" }) do
		settings[toggle] = true
	end

	for i, core in ipairs({ template, Core }) do
		sides[i] = { target = { unit = unit, breed = boss_breed }, widgets = {} }

		for k, bar in ipairs({ { 305, 0 }, { 228, 38.5 } }) do
			sides[i].widgets[k] = UIWidget.init("indicators_" .. i .. k,
				core.create_vanilla_boss_indicator_definition(bar[1], bar[2]))
		end
	end

	local frames = MAX_FRAMES and math.min(MAX_FRAMES, #CELLS) or #CELLS
	local counts = { frames = 0, texts = 0, centred = 0, icons = 0, edges = 0, outlines = 0, shrunk = 0, lower = 0, differences = 0 }

	for f = 1, frames do
		local cell = CELLS[f]
		local bar = f % 2 + 1
		local lists = {}

		ext:clear()

		for k = 1, 1 + f * 5 % #EFFECTS do
			ext:add(EFFECTS[(f + k) % #EFFECTS + 1], 0, 1 + (f * 7 + k * 5) % 16)
		end

		ext:rebuild_keywords()
		settings.dot_numbers_only = f % 7 == 0
		settings.dot_text_font_size = f % 3 == 0 and 24 or 14
		settings.skullcrusher_display = f % 5 == 0 and "percent" or "stacks"
		Core.on_settings_changed()

		for i = 1, 2 do
			local ui_renderer = {
				name = "ui_hud_renderer", gui = { hud_gui = true }, gui_retained = { hud_gui = true },
				ui_scenegraph_queue = {}, alpha_multiplier = cell.renderer_alpha, color_intensity_multiplier = 1,
				base_render_pass = cell.pass and "rp" or nil, render_pass_flag = cell.pass_flag and "render_pass" or nil,
			}
			local render_settings = {
				scale = cell.scale, inverse_scale = 1 / cell.scale, alpha_multiplier = cell.rs_alpha,
				color_intensity_multiplier = cell.intensity or nil, snap_pixel_positions = cell.snap or nil,
				material_flags = cell.flags or nil, hdr = cell.pass == "rp_hdr" or nil, start_layer = cell.start_layer,
			}
			local widget = sides[i].widgets[bar]

			-- Another mod's lower line: one row, which may shrink.
			widget.offset[2] = f % 4 == 0 and 55 or 0
			-- Both widgets by the mod's own writer, each from a target of its own.
			Core.update_vanilla_boss_indicator(widget, sides[i].target, 0.2)
			UIRenderer.begin_pass(ui_renderer, scenegraph, nil, 0, render_settings)
			lists[i] = {}
			capture, additions = lists[i], i == 1 and cell
			UIWidget.draw(widget, ui_renderer)
			capture, additions = false, false
			UIRenderer.end_pass(ui_renderer)
		end

		for _, call in ipairs(lists[2]) do
			local black = call:find(",2=0,3=0,4=0}", 1, true)

			if black and (call:find(SOFT, 1, true) or call:sub(1, 10) == "slug_text ") then
				counts.outlines = counts.outlines + 1
			elseif call:sub(1, 10) == "slug_text " then
				counts.texts = counts.texts + 1
				counts.centred = counts.centred + (call:find("vertical_alignment=" .. Gui.VerticalAlignCenter .. "}", 1, true) and
					1 or 0)
			elseif black then
				counts.edges = counts.edges + 1
			else
				counts.icons = counts.icons + 1
			end
		end

		counts.frames = counts.frames + 1
		counts.shrunk = counts.shrunk + (sides[2].widgets[bar].style.boss_status_icon_16.size[1] < 25 and 1 or 0)
		counts.lower = counts.lower + (f % 4 == 0 and 1 or 0)
		sort(lists[1])
		sort(lists[2])

		for i = 1, math.max(#lists[1], #lists[2]) do
			if not same_call(lists[1][i], lists[2][i]) then
				counts.differences = counts.differences + 1

				if counts.differences <= 20 then
					print(format("frame %d call %d:\n  oracle:  %s\n  current: %s", f, i, tostring(lists[1][i]),
						tostring(lists[2][i])))
				end

				break
			end
		end
	end

	print(format("parity-boss: frames=%d icons=%d edges=%d outlines=%d texts=%d centred=%d shrunk=%d lower=%d differences=%d",
		counts.frames, counts.icons, counts.edges, counts.outlines, counts.texts, counts.centred, counts.shrunk, counts.lower,
		counts.differences))
	os.exit((counts.differences == 0 and counts.texts > 0 and counts.edges > 0) and 0 or 1)
end

if BOSS then
	run_boss()
end

local input_service = setmetatable({}, { __index = function() return function() return false end end })
local frames = MAX_FRAMES and math.min(MAX_FRAMES, #CELLS) or #CELLS
local counts = { frames = 0, in_view = 0, bars = 0, capped = 0, calls = 0, differences = 0, view_differences = 0 }
local reported = 0

local function report(text)
	counts.differences = counts.differences + 1

	if reported < 20 then
		reported = reported + 1
		print(text)
	end
end

for f = 1, frames do
	local cell = CELLS[f]
	local ui_renderer = {
		name = "ui_hud_renderer",
		gui = { hud_gui = true },
		gui_retained = { hud_gui = true },
		ui_scenegraph_queue = {},
		alpha_multiplier = cell.renderer_alpha,
		color_intensity_multiplier = 1,
		base_render_pass = cell.pass and "rp" or nil,
		render_pass_flag = cell.pass_flag and "render_pass" or nil,
		scale = 1,
		inverse_scale = 1,
		dt = 0,
	}
	local render_settings = {
		scale = cell.scale,
		inverse_scale = 1 / cell.scale,
		alpha_multiplier = cell.rs_alpha,
		color_intensity_multiplier = cell.intensity or nil,
		snap_pixel_positions = cell.snap or nil,
		material_flags = cell.flags or nil,
		hdr = cell.pass == "rp_hdr" or nil,
	}

	world_markers._draw_layer = cell.start_layer

	-- The frame's bars and places.
	for j = 1, MARKERS do
		local marker = markers[j]
		local content = marker.widget.content
		local state = STATES[(f * MARKERS + j) % #STATES + 1]
		local unit = units[j]

		marker.bar_logic.health = state[1]
		marker.bar_logic.ghost = state[2]
		unit.extensions.shield_system = state[3] and {} or nil
		objects_by_id[j].shield_health = state[3] and state[3] * 100 or 0
		content.line_of_sight_progress = state[4]
		-- An open window: the alpha is the line of sight.
		content.visibility_delay = 5
		unit.x, unit.y, unit.z = place(f, j, cell.scale)
		-- The hidden breed's bar shows in every second frame, so its widget is drawn both ways.
		mod._healthbar_breed_features[BREED_HIDDEN.name].show_healthbar = f % 2 == 1
	end

	-- The world-marker element, as UIHud runs it (ui_hud.lua:387-396, 433-446).
	world_markers:begin_update(0, 0, ui_renderer, render_settings, input_service)
	world_markers:update(0, 0, ui_renderer, render_settings, input_service)
	world_markers:end_update(0, 0, ui_renderer, render_settings, input_service)

	-- The records: the bar each widget got.
	for j = 1, MARKERS do
		local widget = markers[j].widget
		local style = widget.style
		local e = entries[j]

		e.alpha = widget.alpha_multiplier
		e.vis = widget.visible and 1 or 0
		e.bar_on = style.bar.visible == true
		e.fill_x = style.bar.offset[1]
		e.w_h = style.bar.size[1]
		e.w_g = style.ghost_bar.size[1]
		e.off_g = style.ghost_bar.offset[1]
		e.w_b = style.background.size[1]
		e.off_b = style.background.offset[1]
		e.off_cap = style.bar_end.offset[1]
		e.w_s = style.shield_bar.visible and style.shield_bar.size[1] or 0
	end

	local marker_calls = {}

	capture = marker_calls
	world_markers:draw(0, 0, ui_renderer, render_settings, input_service)

	local draw_calls = {}

	-- The HUD element sets its draw layer as the start layer before drawing (hud_element_base.lua:230).
	render_settings.start_layer = cell.start_layer
	capture = draw_calls
	Draw.draw(draw_state, entries, MARKERS, camera, ui_renderer, render_settings)
	capture = false

	counts.frames = counts.frames + 1
	counts.bars = counts.bars + draw_state.n_bars

	if draw_state.n_bars > 31 then
		counts.capped = counts.capped + 1
	end
	counts.calls = counts.calls + #marker_calls

	for j = 1, MARKERS do
		local e = entries[j]

		if e.bar_on and e.vis > 0 then
			if e.in_view then
				counts.in_view = counts.in_view + 1
			end

			if markers[j].draw ~= e.in_view then
				counts.view_differences = counts.view_differences + 1

				if reported < 20 then
					reported = reported + 1
					print(format("frame %d marker %d: in view %s, world marker drawn %s", f, j, tostring(e.in_view),
						tostring(markers[j].draw)))
				end
			end
		end
	end

	local count = math.max(#marker_calls, #draw_calls)

	for i = 1, count do
		if marker_calls[i] ~= draw_calls[i] then
			report(format("frame %d (%s) call %d:\n  marker: %s\n  draw:   %s", f, describe(cell), i,
				tostring(marker_calls[i]), tostring(draw_calls[i])))

			break
		end
	end
end

local text = format(
	"parity: frames=%d states=%d bars=%d in_view=%d capped_frames=%d calls=%d differences=%d view_differences=%d",
	counts.frames, #STATES, counts.bars, counts.in_view, counts.capped, counts.calls, counts.differences,
	counts.view_differences)

print(text)
os.exit((counts.differences == 0 and counts.view_differences == 0 and counts.calls > 0) and 0 or 1)
