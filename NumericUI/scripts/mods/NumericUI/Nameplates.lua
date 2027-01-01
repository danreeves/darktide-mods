local mod = get_mod("NumericUI")
local PlayerUnitStatus = require("scripts/utilities/attack/player_unit_status")
local UIFonts = require("scripts/managers/ui/ui_fonts")
local UIFontSettings = require("scripts/managers/ui/ui_font_settings")
local UIHudSettings = require("scripts/settings/ui/ui_hud_settings")
local UIRenderer = require("scripts/managers/ui/ui_renderer")
local UISettings = require("scripts/settings/ui/ui_settings")
local UIWidget = require("scripts/managers/ui/ui_widget")

local math_abs = math.abs
local string_find = string.find
local string_sub = string.sub

local WHIP_POSITION_SETTING_ID = "nameplate_whip_into_frenzy_stacks"
local WHIP_STYLE_SETTING_ID = "nameplate_whip_into_frenzy_style"
local MARK_COLOR_SETTING_ID = "nameplate_whip_into_frenzy_mark_color"
local MARK_BACK_COLOR_SETTING_ID = "nameplate_whip_into_frenzy_mark_background_color"
local BUFF_ICON_MATERIAL = "content/ui/materials/icons/buffs/hud/buff_container_with_background"
local BUFF_FRAME_MATERIAL = "content/ui/materials/icons/buffs/hud/buff_frame_with_opacity"
local MARK_MATERIAL = "content/ui/materials/backgrounds/default_square"

local TEXT_STYLE_ID = "numericui_whip_text"
local ICON_STYLE_ID = "numericui_whip_icon"
local FRAME_STYLE_ID = "numericui_whip_frame"
local MARK_STYLE_IDS = { "numericui_whip_mark_1", "numericui_whip_mark_2", "numericui_whip_mark_3" }
local MARK_BACK_STYLE_IDS = { "numericui_whip_mark_back_1", "numericui_whip_mark_back_2", "numericui_whip_mark_back_3" }
local NUM_MARKS = #MARK_STYLE_IDS

--- Sizes next to a name at its full size. The world marker element scales them down with distance.
local NAME_GAP = 8
local ABOVE_GAP = 1
local PART_GAP = 4
local WHIP_STACKS_HEIGHT = 21
local ICON_SIZE = 20
local FRAME_SIZE = 31
local TEXT_FONT_SIZE = 20
--- Widths of "2" or "?" and of "~2" at that font size, measured in game.
local TEXT_WIDTH = 11
local ESTIMATE_TEXT_WIDTH = 21
--- The lash marks' own "~", which the font draws above the middle of its line.
local MARKER_FONT_SIZE = 16
local MARKER_WIDTH = 8
local MARKER_Y = 3
local MARK_WIDTH = 4
local MARK_LENGTH = 16
local MARK_BORDER = 1
local MARK_SPACING = 9
local MARKS_WIDTH = 30
--- The engine turns counter-clockwise, so this leans a mark to the right.
local MARK_ANGLE = -0.35

--- Wide enough for any name on one line.
local UNWRAPPED_WIDTH = 4000
--- How far a name that doesn't shrink evenly may change in size before it is measured again.
local PIXEL_SCALE_STEP = 0.01
local measure_box = { 0, 0 }
local measure_options = {}

--- Returns whether the stacks are shown, on their own as they share the name's content.
-- tab: content widget content
-- treturn: bool
local function whip_stacks_visible(content)
	return content.numericui_whip_visible and not content.is_clamped
end

--- Returns whether any of a lash mark is shown.
-- tab: content widget content
-- tab: style pass style
-- treturn: bool
local function whip_mark_visible(content, style)
	return style.fill > 0 and whip_stacks_visible(content)
end

--- Shortens a lash mark to its fill, here because the element scales the marks after their update.
-- tab: _content widget content
-- tab: style pass style
local function shorten_whip_mark(_content, style)
	local size = style.size
	local full_size = style.area_size

	size[1] = full_size[1]
	size[2] = full_size[2] * style.fill
end

--- Adds a lash mark or its background to a nameplate's definition.
-- tab: definition widget definition
-- string: style_id pass style id
-- tab: color colour
-- int: layer layer offset
-- number: border width around the mark
local function add_whip_mark_pass(definition, style_id, color, layer, border)
	local width = MARK_WIDTH + 2 * border
	local length = MARK_LENGTH + 2 * border

	UIWidget.add_definition_pass(definition, {
		value = MARK_MATERIAL,
		style_id = style_id,
		pass_type = "rotated_texture",
		visibility_function = whip_mark_visible,
		change_function = shorten_whip_mark,
		style = {
			-- half a turn more, so that the end that stays in place while the mark is shortened is the lower one
			angle = MARK_ANGLE + math.pi,
			fill = 0,
			size = { width, length },
			-- the element scales this one instead of size
			area_size = { width, length },
			default_size = { width, length },
			offset = { 0, 0, layer },
			default_offset = { 0, 0 },
			pivot = { width / 2, length / 2 },
			default_pivot = { width / 2, length / 2 },
			color = color,
		},
	})
end

--- Adds the parts of the Whip Into Frenzy stacks to a nameplate's definition.
-- tab: definition widget definition
local function add_whip_passes(definition)
	local has_marks = mod:get(WHIP_STYLE_SETTING_ID) == "marks"
	local mark_color = has_marks and mod:get(MARK_COLOR_SETTING_ID)

	UIWidget.add_definition_pass(definition, {
		value = "",
		value_id = "numericui_whip_text",
		style_id = TEXT_STYLE_ID,
		pass_type = "text",
		visibility_function = whip_stacks_visible,
		style = {
			font_type = UIFontSettings.hud_body.font_type,
			font_size = TEXT_FONT_SIZE,
			default_font_size = TEXT_FONT_SIZE,
			vertical_alignment = "center",
			text_vertical_alignment = "center",
			text_horizontal_alignment = "left",
			size = { 2 * ESTIMATE_TEXT_WIDTH, TEXT_FONT_SIZE },
			offset = { 0, 0, 5 },
			default_offset = { 0, 0 },
			-- the lash marks' "~" and "?" match them
			text_color = mark_color or UIFontSettings.hud_body.text_color,
			drop_shadow = true,
		},
	})

	if has_marks then
		local back_color = mod:get(MARK_BACK_COLOR_SETTING_ID)

		for i = 1, NUM_MARKS do
			add_whip_mark_pass(definition, MARK_BACK_STYLE_IDS[i], back_color, 3, MARK_BORDER)
			add_whip_mark_pass(definition, MARK_STYLE_IDS[i], mark_color, 4, 0)
		end

		return
	end

	local icon, gradient_map = mod.whip_buff_icon()

	if not icon or not gradient_map then
		return
	end

	UIWidget.add_definition_pass(definition, {
		value = BUFF_ICON_MATERIAL,
		style_id = ICON_STYLE_ID,
		pass_type = "texture",
		visibility_function = whip_stacks_visible,
		style = {
			vertical_alignment = "center",
			horizontal_alignment = "center",
			size = { ICON_SIZE, ICON_SIZE },
			default_size = { ICON_SIZE, ICON_SIZE },
			offset = { 0, 0, 3 },
			default_offset = { 0, 0 },
			color = { 255, 255, 255, 255 },
			material_values = {
				talent_icon = icon,
				gradient_map = gradient_map,
				progress = 1,
				opacity = 1,
			},
		},
	})
	UIWidget.add_definition_pass(definition, {
		value = BUFF_FRAME_MATERIAL,
		style_id = FRAME_STYLE_ID,
		pass_type = "texture",
		visibility_function = whip_stacks_visible,
		style = {
			vertical_alignment = "center",
			horizontal_alignment = "center",
			size = { FRAME_SIZE, FRAME_SIZE },
			default_size = { FRAME_SIZE, FRAME_SIZE },
			offset = { 0, 0, 4 },
			default_offset = { 0, 0 },
			color = UIHudSettings.color_tint_main_2,
			material_values = {
				opacity = 1,
			},
		},
	})
end

--- Hides the icon and frame unless their materials and textures are loaded, as the team panels do.
-- tab: style widget style
-- treturn: bool whether the icon is shown
local function set_up_whip_icon(style)
	local icon_style = style[ICON_STYLE_ID]

	if not icon_style then
		return false
	end

	local material_values = icon_style.material_values

	icon_style.visible = Application.can_get_resource("material", BUFF_ICON_MATERIAL)
		and Application.can_get_resource("texture", material_values.talent_icon)
		and Application.can_get_resource("texture", material_values.gradient_map)
		or false
	style[FRAME_STYLE_ID].visible = icon_style.visible and Application.can_get_resource("material", BUFF_FRAME_MATERIAL)

	return icon_style.visible
end

--- Returns whether a teammate is dead or waiting for rescue, which is when the team panels hide their stacks.
-- param: unit teammate's unit
-- treturn: bool
local function is_dead_or_hogtied(unit)
	if not HEALTH_ALIVE[unit] then
		return true
	end

	local unit_data_extension = ScriptUnit.has_extension(unit, "unit_data_system")

	return unit_data_extension ~= nil
		and PlayerUnitStatus.is_hogtied(unit_data_extension:read_component("character_state"))
end

--- Measures where a name and its title are around the nameplate's centre, in sizes at the name's full size.
-- Distance shrinks the font, but not the box its text wraps in or a size another mod gives a part of the name.
-- tab: layout nameplate's layout
-- param: ui_renderer UI renderer
-- tab: header_style name's style
-- string: header_text name, with a title on a line of its own
-- number: pixel_scale size on screen, with the nameplate's scale and the UI's
local function measure_name(layout, ui_renderer, header_style, header_text, pixel_scale)
	local font_type = header_style.font_type
	local font_size = header_style.default_font_size * pixel_scale
	local box_width = header_style.size[1]
	local wrap_width = box_width * ui_renderer.scale
	local box_height = header_style.size[2] * ui_renderer.scale
	local options = UIFonts.get_font_options_by_style(header_style, measure_options)
	local text_size = UIRenderer.text_size
	local line_end = string_find(header_text, "\n", 1, true)
	local name = line_end and string_sub(header_text, 1, line_end - 1) or header_text

	measure_box[1] = UNWRAPPED_WIDTH * pixel_scale
	measure_box[2] = box_height

	local unwrapped_width = text_size(ui_renderer, header_text, font_type, font_size, measure_box, options, true)

	measure_box[1] = wrap_width

	local name_width, name_height, name_min =
		text_size(ui_renderer, name, font_type, font_size, measure_box, options, true)
	local name_left = (name_min[1] - wrap_width / 2) / pixel_scale
	local _, height, min = text_size(ui_renderer, header_text, font_type, font_size, measure_box, options, true)

	layout.header_text = header_text
	layout.box_width = box_width
	layout.pixel_scale = pixel_scale
	layout.shrinks_unevenly = unwrapped_width > box_width * pixel_scale
		or string_find(header_text, "{#size(", 1, true) ~= nil
	layout.name_width = name_width / pixel_scale
	layout.name_left = name_left
	layout.name_right = name_left + layout.name_width
	layout.name_y = (name_height - height) / 2 / pixel_scale
	layout.top = (min[2] - box_height / 2) / pixel_scale
end

--- Moves a part at once, as the element only lets it glide to a new default_offset.
-- tab: pass_style part's style
-- number: x horizontal offset at full size
-- number: y vertical offset at full size
-- number: scale nameplate's scale
local function place(pass_style, x, y, scale)
	local default_offset = pass_style.default_offset
	local offset = pass_style.offset

	default_offset[1] = x
	default_offset[2] = y
	offset[1] = x * scale
	offset[2] = y * scale
end

--- Places the stacks above, before or after the measured name, or in its place without one.
-- tab: layout nameplate's layout
-- tab: style widget style
-- number: scale nameplate's scale
-- ?bool: is_estimate whether the stacks are marked with "~", nil while they are unknown
local function place_whip_stacks(layout, style, scale, is_estimate)
	local has_marks = layout.has_marks
	local graphic_width = 0
	local text_width = TEXT_WIDTH
	local text_font_size = TEXT_FONT_SIZE
	local text_y = 0

	if not has_marks then
		graphic_width = layout.has_icon and ICON_SIZE or 0
		text_width = is_estimate and ESTIMATE_TEXT_WIDTH or TEXT_WIDTH
	elseif is_estimate ~= nil then
		graphic_width = MARKS_WIDTH
		text_width = is_estimate and MARKER_WIDTH or 0
		text_font_size = MARKER_FONT_SIZE
		text_y = MARKER_Y
	end

	local gap = graphic_width > 0 and text_width > 0 and PART_GAP or 0
	local width = graphic_width + gap + text_width
	local position = layout.position
	local x = -width / 2
	local y = 0

	if layout.name_width > 0 then
		if position == "before" then
			x = layout.name_left - NAME_GAP - width
			y = layout.name_y
		elseif position == "after" then
			x = layout.name_right + NAME_GAP
			y = layout.name_y
		else
			y = layout.top - ABOVE_GAP - WHIP_STACKS_HEIGHT / 2
		end
	end

	-- the "~" stands in front of the lash marks, and the count behind the icon
	local text_x = has_marks and x or x + graphic_width + gap
	local graphic_x = has_marks and x + text_width + gap or x
	local text_style = style[TEXT_STYLE_ID]

	text_style.default_font_size = text_font_size
	place(text_style, text_x, y + text_y, scale)

	if has_marks then
		for i = 1, NUM_MARKS do
			local mark_x = graphic_x + MARKS_WIDTH / 2 + (i - (NUM_MARKS + 1) / 2) * MARK_SPACING - MARK_WIDTH / 2
			local mark_y = y - MARK_LENGTH / 2

			place(style[MARK_STYLE_IDS[i]], mark_x, mark_y, scale)
			place(style[MARK_BACK_STYLE_IDS[i]], mark_x - MARK_BORDER, mark_y - MARK_BORDER, scale)
		end
	elseif layout.has_icon then
		place(style[ICON_STYLE_ID], graphic_x + ICON_SIZE / 2, y, scale)
		place(style[FRAME_STYLE_ID], graphic_x + ICON_SIZE / 2, y, scale)
	end

	layout.is_estimate = is_estimate
end

--- Shows a teammate's Whip Into Frenzy stacks on their nameplate, or hides them.
-- tab: layout nameplate's layout
-- param: ui_renderer UI renderer
-- tab: widget nameplate widget
-- tab: marker world marker
local function update_whip_stacks(layout, ui_renderer, widget, marker)
	local content = widget.content
	local unit = marker.unit
	local text, progress, count, is_estimate = nil, nil, nil, nil

	-- DMF doesn't turn this off with the mod
	if mod:is_enabled() and not is_dead_or_hogtied(unit) then
		text, progress, count, is_estimate = mod.whip_stacks_text(
			unit,
			ScriptUnit.has_extension(unit, "buff_system"),
			mod.setting("nameplate_whip_into_frenzy_estimate_symbol")
		)
	end

	content.numericui_whip_visible = text ~= nil

	if not text or content.is_clamped then
		return
	end

	local style = widget.style
	local scale = marker.scale
	local header_style = style.header_text
	local header_text = content.header_text
	local pixel_scale = scale * ui_renderer.scale

	-- other mods change the name and its box later. A name that shrinks unevenly is also measured again in steps while
	-- its size changes, and once more when it stops
	if
		header_text ~= layout.header_text
		or header_style.size[1] ~= layout.box_width
		or layout.shrinks_unevenly
			and pixel_scale ~= layout.pixel_scale
			and (
				pixel_scale == layout.last_pixel_scale
				or math_abs(pixel_scale - layout.pixel_scale) > PIXEL_SCALE_STEP
			)
	then
		measure_name(layout, ui_renderer, header_style, header_text, pixel_scale)
		place_whip_stacks(layout, style, scale, is_estimate)
	elseif is_estimate ~= layout.is_estimate then
		place_whip_stacks(layout, style, scale, is_estimate)
	end

	layout.last_pixel_scale = pixel_scale

	local text_style = style[TEXT_STYLE_ID]

	text_style.font_size = text_style.default_font_size * scale

	if layout.has_marks then
		if count then
			text = is_estimate and "~" or ""
		end

		for i = 1, NUM_MARKS do
			local fill = 0

			if count then
				fill = i < count and 1 or i == count and progress or 0
			end

			style[MARK_STYLE_IDS[i]].fill = fill
			style[MARK_BACK_STYLE_IDS[i]].fill = count and 1 or 0
		end
	elseif layout.has_icon then
		style[ICON_STYLE_ID].material_values.progress = progress or 1
	end

	content.numericui_whip_text = text
end

--- Has a nameplate that was created with the stacks' parts update them before itself.
-- Every marker has its own copy of the template.
-- tab: widget nameplate widget
-- tab: marker world marker
local function set_up_whip_stacks(widget, marker)
	local style = widget.style

	if not style[TEXT_STYLE_ID] then
		return
	end

	local layout = {
		position = mod:get(WHIP_POSITION_SETTING_ID),
		has_marks = style[MARK_STYLE_IDS[1]] ~= nil,
		has_icon = set_up_whip_icon(style),
		is_estimate = nil,
		header_text = nil,
		box_width = 0,
		pixel_scale = 0,
		last_pixel_scale = 0,
		shrinks_unevenly = false,
		name_width = 0,
		name_left = 0,
		name_right = 0,
		name_y = 0,
		top = 0,
	}
	local template = marker.template
	local update_function = template.update_function

	template.update_function = function(parent, ui_renderer, marker_widget, updated_marker, marker_template, dt, t)
		update_whip_stacks(layout, ui_renderer, marker_widget, updated_marker)

		return update_function(parent, ui_renderer, marker_widget, updated_marker, marker_template, dt, t)
	end
end

mod:hook_require(
	"scripts/ui/hud/elements/world_markers/templates/world_marker_template_nameplate_combat",
	function(instance)
		mod:hook(instance, "create_widget_defintion", function(func, ...)
			local widget_definition = func(...)

			if mod:get(WHIP_POSITION_SETTING_ID) ~= "off" then
				add_whip_passes(widget_definition)
			end

			return widget_definition
		end)

		mod:hook(instance, "on_enter", function(func, widget, marker)
			func(widget, marker)
			if mod:get("archetype_icons_in_nameplates") then
				local data = marker.data
				local content = widget.content
				local profile = data:profile()
				local archetype = profile and profile.archetype
				local archetype_name = archetype and archetype.name
				local symbol_string = archetype_name and UISettings.archetype_font_icon[archetype_name] or ""
				local replace_string = mod:get("color_nameplate") and "{#reset%(%)}" or ""

				content.header_text = content.header_text:gsub(replace_string, symbol_string)
				content.icon_text = content.icon_text:gsub(replace_string, symbol_string)
			end

			set_up_whip_stacks(widget, marker)
		end)
	end
)
