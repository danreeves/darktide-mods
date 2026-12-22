local mod = get_mod("NumericUI")

local UIWorkspaceSettings = require("scripts/settings/ui/ui_workspace_settings")
local UIWidget = require("scripts/managers/ui/ui_widget")

local math_floor = math.floor
local math_fmod = math.fmod
local string_format = string.format

local font_size = 24
local size = { 60, font_size }
local scenegraph_definition = {
	screen = UIWorkspaceSettings.screen,
	container = {
		parent = "screen",
		scale = "fit",
		vertical_alignment = "bottom",
		horizontal_alignment = "right",
		size = size,
		position = { 0, 0, 200 },
	},
}

local style = {
	line_spacing = 1.2,
	font_size = font_size,
	drop_shadow = true,
	font_type = "machine_medium",
	text_color = Color.terminal_text_header(255, true),
	size = size,
	text_horizontal_alignment = "center",
	text_vertical_alignment = "center",
}
local widget_definitions = {
	timer = UIWidget.create_definition(
		{ {
			value_id = "text",
			style_id = "text",
			pass_type = "text",
			style = style,
		} },
		"container"
	),
}

local HudElementMissionTimer = class("HudElementMissionTimer", "HudElementBase")

--- Creates the element's widget.
-- tab: self mission timer HUD element
-- tab: parent player HUD
-- int: draw_layer draw layer
-- number: start_scale HUD scale
HudElementMissionTimer.init = function(self, parent, draw_layer, start_scale)
	HudElementMissionTimer.super.init(self, parent, draw_layer, start_scale, {
		scenegraph_definition = scenegraph_definition,
		widget_definitions = widget_definitions,
	})

	self._is_in_hub = mod._is_in_hub()
end

--- Returns a time as minutes and seconds. It starts over after an hour.
-- number: time seconds
-- treturn: string
HudElementMissionTimer._disp_time = function(time)
	local minutes = math_floor(math_fmod(time, 3600) / 60)
	local seconds = math_floor(math_fmod(time, 60))
	return string_format("%02d:%02d", minutes, seconds)
end

--- Updates the timer once a second, or hides it.
-- tab: self mission timer HUD element
-- number: dt seconds since the last frame
-- number: t HUD time
-- param: ui_renderer UI renderer
-- tab: render_settings render settings
-- tab: input_service input service
HudElementMissionTimer.update = function(self, dt, t, ui_renderer, render_settings, input_service)
	HudElementMissionTimer.super.update(self, dt, t, ui_renderer, render_settings, input_service)

	local widget = self._widgets_by_name.timer
	local enabled = mod.setting("show_mission_timer")
	local active = not mod.setting("mission_timer_in_overlay")

	local gameplay_input_service = Managers.input:get_input_service("Ingame")

	if gameplay_input_service:get("tactical_overlay_hold") then
		active = true
	end

	if enabled and active and not self._is_in_hub then
		local second = math_floor(Managers.time:time("gameplay"))

		if second ~= self._displayed_second then
			self._displayed_second = second
			widget.content.text = self._disp_time(second)
			widget.dirty = true
		end
	elseif widget.content.text ~= "" then
		self._displayed_second = nil
		widget.content.text = ""
		widget.dirty = true
	end
end

return HudElementMissionTimer
