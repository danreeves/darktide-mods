local mod = get_mod("ProfilePictures")
local UIWidget = require("scripts/managers/ui/ui_widget")

local _apply_profile_image = mod.apply_profile_image
local location_enabled = mod.location_enabled
local player_panel_settings = mod.player_panel_settings

local hud_types = {
	"PersonalPlayerPanel",
	"PersonalPlayerPanelHub",
	"TeamPlayerPanel",
	"TeamPlayerPanelHub",
}

local DEFINITION_PATHS = {
	"scripts/ui/hud/elements/personal_player_panel/hud_element_personal_player_panel_definitions",
	"scripts/ui/hud/elements/personal_player_panel_hub/hud_element_personal_player_panel_hub_definitions",
	"scripts/ui/hud/elements/team_player_panel/hud_element_team_player_panel_definitions",
	"scripts/ui/hud/elements/team_player_panel_hub/hud_element_team_player_panel_hub_definitions",
}

local PORTRAIT_MATERIAL = "content/ui/materials/base/ui_portrait_frame_base"
--- Vanilla's portrait without a render. It still draws a skull placeholder in the middle, so it's no frame layer.
local NO_RENDER_MATERIAL = "content/ui/materials/base/ui_portrait_frame_base_no_render"

--- An older frame's texture is see-through in the middle, so drawn on its own it frames the picture layer below.
local FRAME_TEXTURE_MATERIAL = "content/ui/materials/base/ui_default_base"
local DEFAULT_FRAME_TEXTURE = "content/ui/textures/nameplates/portrait_frames/default"

--- Draws the whole avatar with its transparency, where the portrait material would only draw its middle.
local PICTURE_MATERIAL = FRAME_TEXTURE_MATERIAL

--- The frame opening, about x 10-80 and y 12-89 of 90x100. The portrait material draws the same part of its quad.
local WINDOW_TOP = 12 / 100
local WINDOW_HEIGHT = 77 / 100
local WINDOW_MIDDLE = WINDOW_TOP + WINDOW_HEIGHT * 0.5

--- Vanilla draws the frame at 0 and the status icon above it, so the picture and its background square go below.
local PICTURE_Z = -1
local BACKGROUND_Z = -2

--- Panels with a split portrait, for settings changes to reach. Weak, so no destroyed panel is kept alive.
local split_panels = setmetatable({}, { __mode = "k" })

--- Returns whether the square behind the picture shows: while it isn't transparent and the frame isn't hidden.
-- It may only read its arguments, as a mods reload leaves an older copy of it in the cached definitions.
-- tab: _content widget content
-- tab: style background square's style
-- treturn: bool
local function _background_visible(_content, style)
	return style.color[1] > 0 and style.parent.texture.visible ~= false
end

--- Adds the picture layer and its background square under the vanilla portrait pass, which becomes the frame layer.
-- HUD Tweaker only edits style fields that already exist, so both define their size and offset.
-- tab: instance panel definitions
local function _add_profile_picture_passes(instance)
	local player_icon = instance.widget_definitions.player_icon

	-- The definitions stay cached across a mod reload, so only add the passes once
	if not player_icon or player_icon.style.profile_picture then
		return
	end

	local icon_size = instance.scenegraph_definition.player_icon.size

	UIWidget.add_definition_pass(player_icon, {
		pass_type = "rect",
		style_id = "profile_picture_background",
		visibility_function = _background_visible,
		style = {
			color = { 0, 0, 0, 0 },
			size = { icon_size[1], icon_size[2] },
			offset = { 0, 0, BACKGROUND_Z },
		},
	})
	UIWidget.add_definition_pass(player_icon, {
		pass_type = "texture",
		style_id = "profile_picture",
		value_id = "profile_picture",
		value = NO_RENDER_MATERIAL,
		style = {
			-- The frame layer draws the frame, so this one keeps its frame slot empty
			material_values = {
				portrait_frame_texture = "",
				use_placeholder_texture = 0,
			},
			-- Starts transparent, so a panel draws as vanilla until it has a portrait to split off
			color = { 0, 255, 255, 255 },
			size = { icon_size[1], icon_size[2] },
			offset = { 0, 0, PICTURE_Z },
		},
	})
end

--- Puts the picture passes back if they are missing, right before a panel builds its widgets from the definitions.
-- Another mod's hook_require, such as ShowInsignias', can replace player_icon after ours ran.
-- func: func vanilla function
-- tab: self player panel
-- tab: definitions panel definitions
-- ?tab: widgets array to add the widgets to
-- ?tab: widgets_by_name widgets by name
-- treturn: tab widgets
-- treturn: tab widgets by name
local function _create_widgets(func, self, definitions, widgets, widgets_by_name)
	_add_profile_picture_passes(definitions)

	return func(self, definitions, widgets, widgets_by_name)
end

--- Panel classes already logged, so a player_icon without the picture layer is only reported once.
local reported_missing_passes = {}

--- Returns a panel's player icon while the panel is alive and the icon has the picture layer.
-- An icon without the layer is logged once per panel class.
-- tab: self player panel
-- treturn: ?tab widget
local function _player_icon_widget(self)
	if self.__deleted or self.destroyed then
		return nil
	end

	local widgets_by_name = self._widgets_by_name
	local widget = widgets_by_name and widgets_by_name.player_icon

	if widget then
		local style = widget.style

		if style.profile_picture then
			return widget
		end

		local class_name = self.__class_name

		if not reported_missing_passes[class_name] then
			reported_missing_passes[class_name] = true

			mod:info("%s player_icon is missing the ProfilePictures passes, insignia=%s", class_name, tostring(style.insignia ~= nil))
		end
	end

	return nil
end

--- Returns whether the picture layer holds a character render (`texture_icon`) or a profile picture (`texture_map`).
-- tab: widget player icon
-- treturn: bool
local function _holds_portrait(widget)
	local picture_values = widget.style.profile_picture.material_values

	return picture_values.texture_icon ~= nil or picture_values.texture_map ~= nil
end

--- Copies an ARGB colour's channels into another colour.
-- tab: destination colour to write to
-- tab: source colour to copy
local function _copy_color(destination, source)
	destination[1] = source[1]
	destination[2] = source[2]
	destination[3] = source[3]
	destination[4] = source[4]
end

--- Leaves only the frame on the vanilla pass, as the picture layer draws the portrait.
-- An older or default frame is drawn from its texture. A newer one is its own material and only loses the portrait.
-- tab: widget player icon
local function _strip_frame_layer(widget)
	local content = widget.content
	local material_values = widget.style.texture.material_values
	local texture = content.texture

	if texture == PORTRAIT_MATERIAL or texture == NO_RENDER_MATERIAL or texture == FRAME_TEXTURE_MATERIAL then
		content.texture = FRAME_TEXTURE_MATERIAL
		-- Vanilla keeps writing the frame into portrait_frame_texture, which the plain material doesn't have
		material_values.texture_map = material_values.portrait_frame_texture or material_values.texture_map or DEFAULT_FRAME_TEXTURE
		material_values.portrait_frame_texture = nil
		-- Vanilla's shading only ever darkens the portrait, so it stays on the picture layer and off this frame
		material_values.desaturation = 0
		material_values.intensity = 1
	else
		material_values.texture_map = nil
	end

	material_values.use_placeholder_texture = 0
	material_values.texture_icon = nil
end

--- Puts the frame and the shading back where vanilla keeps them, and a plain frame back on the no-render material.
-- tab: widget player icon
local function _restore_frame_layer(widget)
	local content = widget.content
	local style = widget.style
	local material_values = style.texture.material_values
	local picture_values = style.profile_picture.material_values

	if content.texture == FRAME_TEXTURE_MATERIAL then
		content.texture = NO_RENDER_MATERIAL
	end

	-- The picture layer holds vanilla's shading, which the plain frame had set aside
	material_values.desaturation = picture_values.desaturation
	material_values.intensity = picture_values.intensity

	-- Vanilla may already have put its own material back, which still needs the frame
	if material_values.texture_map then
		material_values.portrait_frame_texture = material_values.portrait_frame_texture or material_values.texture_map
		material_values.texture_map = nil
	end
end

--- Gives a character render the panel's own quad, as vanilla draws it.
-- tab: self player panel
-- tab: style player icon's style
local function _set_render_geometry(self, style)
	local icon_size = self._ui_scenegraph.player_icon.size
	local picture_style = style.profile_picture
	local size = picture_style.size
	local offset = picture_style.offset

	size[1] = icon_size[1]
	size[2] = icon_size[2]
	offset[1] = 0
	offset[2] = 0
end

--- Centres a profile picture on the frame opening, in a square as tall as the opening.
-- `Profile picture size` scales the picture, but not the background square behind it.
-- tab: self player panel
-- tab: style player icon's style
local function _set_picture_geometry(self, style)
	local icon_size = self._ui_scenegraph.player_icon.size
	local icon_width = icon_size[1]
	local icon_height = icon_size[2]
	local side = icon_height * WINDOW_HEIGHT
	local picture_side = side * player_panel_settings.picture_scale
	local picture_style = style.profile_picture
	local size = picture_style.size
	local offset = picture_style.offset

	size[1] = picture_side
	size[2] = picture_side
	offset[1] = (icon_width - picture_side) * 0.5
	offset[2] = icon_height * WINDOW_MIDDLE - picture_side * 0.5

	local background_style = style.profile_picture_background

	size = background_style.size
	offset = background_style.offset
	size[1] = side
	size[2] = side
	offset[1] = (icon_width - side) * 0.5
	offset[2] = icon_height * WINDOW_TOP
end

--- Darkens the picture as far as vanilla darkens the portrait, as a plain texture can't be greyed.
-- It starts from white, so the tint of your own mission panel only reaches the frame.
-- tab: style player icon's style
local function _set_picture_color(style)
	local picture_style = style.profile_picture
	local brightness = 255 * (picture_style.material_values.intensity or 1)
	local color = picture_style.color

	color[1] = 255
	color[2] = brightness
	color[3] = brightness
	color[4] = brightness
end

--- Gives the background square the chosen colour, darkened along with the picture in front of it.
-- tab: style player icon's style
local function _set_background_color(style)
	local intensity = style.profile_picture.material_values.intensity or 1
	local background_color = player_panel_settings.background_color
	local color = style.profile_picture_background.color

	color[1] = 255
	color[2] = background_color[2] * intensity
	color[3] = background_color[3] * intensity
	color[4] = background_color[4] * intensity
end

--- Applies the `Portrait frames` setting to a split portrait and registers its panel for settings changes.
-- tab: self player panel
-- tab: widget player icon
local function _finish_split(self, widget)
	widget.style.texture.visible = player_panel_settings.portrait_frames
	split_panels[self] = true
	widget.dirty = true
end

--- Moves the character render vanilla just gave the frame layer onto the picture layer.
-- It keeps vanilla's quad and tint, so bots and players without a picture look as before.
-- tab: self player panel
-- tab: widget player icon
local function _show_render(self, widget)
	local style = widget.style
	local frame_style = style.texture
	local frame_values = frame_style.material_values
	local picture_style = style.profile_picture
	local picture_values = picture_style.material_values

	-- The portrait material draws its default frame unless this slot is "", and _show_picture removes the slot
	picture_values.portrait_frame_texture = ""
	picture_values.texture_map = nil
	picture_values.use_placeholder_texture = 0
	picture_values.rows = frame_values.rows
	picture_values.columns = frame_values.columns
	picture_values.grid_index = frame_values.grid_index
	picture_values.texture_icon = frame_values.texture_icon
	widget.content.profile_picture = PORTRAIT_MATERIAL
	_copy_color(picture_style.color, frame_style.color)
	style.profile_picture_background.color[1] = 0

	_set_render_geometry(self, style)
	_strip_frame_layer(widget)
	_finish_split(self, widget)
end

--- Shows a profile picture on the picture layer, as a plain texture that is neither cropped nor stretched.
-- tab: self player panel
-- tab: widget player icon
-- param: texture profile picture
local function _show_picture(self, widget, texture)
	local style = widget.style
	local picture_values = style.profile_picture.material_values

	-- The plain texture has neither of the portrait material's texture slots
	picture_values.portrait_frame_texture = nil
	picture_values.texture_icon = nil
	picture_values.texture_map = texture
	widget.content.profile_picture = PICTURE_MATERIAL

	_set_picture_color(style)
	_set_picture_geometry(self, style)
	_set_background_color(style)
	_strip_frame_layer(widget)
	_finish_split(self, widget)
end

--- Empties the picture layer and hides it and its background square.
-- Switching materials gives the pass a fresh one, so no render target or picture stays referenced.
-- tab: widget player icon
local function _clear_picture_layer(widget)
	local style = widget.style
	local picture_style = style.profile_picture
	local picture_values = picture_style.material_values

	widget.content.profile_picture = NO_RENDER_MATERIAL
	picture_values.texture_icon = nil
	picture_values.texture_map = nil
	picture_style.color[1] = 0
	style.profile_picture_background.color[1] = 0
	widget.dirty = true
end

--- Loads the player's profile picture along with vanilla's portrait and shows it once it has loaded.
-- tab: self player panel
local function _load_portrait_icon(self)
	if not location_enabled.player_hud then
		return
	end

	local player = self._player
	local player_info = mod.player_info_for_player(player)

	mod.load_profile_image(player_info, function(texture)
		-- Disabling the mod merged the layers, and its hooks no longer keep them in step
		if not mod:is_enabled() or self.__deleted or self.destroyed or self._player ~= player then
			return
		end

		self._profile_picture_texture = texture

		local widget = _player_icon_widget(self)

		if widget then
			_show_picture(self, widget, texture)
		end
	end, true)
end

--- Splits the portrait again after vanilla put the finished character render on the frame layer.
-- tab: self player panel
local function _cb_set_player_icon(self)
	local widget = _player_icon_widget(self)

	if not widget then
		return
	end

	local texture = self._profile_picture_texture

	if texture then
		_show_picture(self, widget, texture)
	else
		_show_render(self, widget)
	end
end

--- Runs after vanilla dropped the render and put its no-render material back on the frame layer.
-- A profile picture stays, so only its frame is split off again. Anything else goes with the render.
-- tab: self player panel
local function _cb_unset_player_icon(self)
	local widget = _player_icon_widget(self)

	if not widget then
		return
	end

	if self._profile_picture_texture then
		_strip_frame_layer(widget)
		widget.dirty = true
	else
		_clear_picture_layer(widget)
		_restore_frame_layer(widget)
	end
end

--- Forgets the picture and gives the panel vanilla's look until the next portrait lands.
-- Runs at the start of every portrait load, so the previous player's picture never carries over.
-- tab: self player panel
local function _unload_portrait_icon(self)
	self._profile_picture_texture = nil

	local widget = _player_icon_widget(self)

	if widget then
		_clear_picture_layer(widget)
		_restore_frame_layer(widget)
	end
end

--- Takes the portrait off the frame layer again while the picture layer holds one.
-- Vanilla rewrites the frame layer when a frame item loads or unloads, or a new portrait is requested.
-- tab: self player panel
local function _restrip_frame_layer(self)
	local widget = _player_icon_widget(self)

	if widget and _holds_portrait(widget) then
		_strip_frame_layer(widget)
		widget.dirty = true
	end
end

--- Passes vanilla's portrait shading on to the picture layer and the background square.
-- Vanilla shades a dead or disabled player, and one who carries a luggable.
-- tab: self player panel
local function _set_shadowing_portrait(self)
	local widget = _player_icon_widget(self)

	if not widget then
		return
	end

	local style = widget.style
	local frame_values = style.texture.material_values
	local picture_values = style.profile_picture.material_values

	picture_values.desaturation = frame_values.desaturation
	picture_values.intensity = frame_values.intensity

	if widget.content.texture == FRAME_TEXTURE_MATERIAL then
		frame_values.desaturation = 0
		frame_values.intensity = 1
	end

	if self._profile_picture_texture then
		_set_picture_color(style)
		_set_background_color(style)
	end

	widget.dirty = true
end

--- Applies the portrait settings to the split panels on screen, where they are plain style values.
function mod.refresh_player_panels()
	local portrait_frames = player_panel_settings.portrait_frames

	for panel in pairs(split_panels) do
		local widget = _player_icon_widget(panel)

		if widget then
			local style = widget.style

			style.texture.visible = portrait_frames

			if panel._profile_picture_texture then
				_set_picture_geometry(panel, style)
				_set_background_color(style)
			end

			widget.dirty = true
		else
			split_panels[panel] = nil
		end
	end
end

--- Gives each split panel vanilla's single pass back, as the hooks that keep the layers in step stop with the mod.
function mod.merge_player_panel_layers()
	for panel in pairs(split_panels) do
		local widget = _player_icon_widget(panel)

		if widget then
			local style = widget.style
			local frame_style = style.texture

			_restore_frame_layer(widget)

			if _holds_portrait(widget) then
				local content = widget.content
				local frame_values = frame_style.material_values
				local picture_values = style.profile_picture.material_values
				local picture_texture = picture_values.texture_map

				if content.texture == NO_RENDER_MATERIAL then
					content.texture = PORTRAIT_MATERIAL
				end

				-- A profile picture goes into the icon slot as one whole cell, as on the other surfaces
				if picture_texture then
					_apply_profile_image(widget, "texture", picture_texture)
				else
					frame_values.use_placeholder_texture = 0
					frame_values.rows = picture_values.rows
					frame_values.columns = picture_values.columns
					frame_values.grid_index = picture_values.grid_index
					frame_values.texture_icon = picture_values.texture_icon
				end
			end

			frame_style.visible = nil

			_clear_picture_layer(widget)
		end

		split_panels[panel] = nil
	end
end

for _, hud_type in ipairs(hud_types) do
	local class_name = "HudElement" .. hud_type

	mod:hook(class_name, "_create_widgets", _create_widgets)
	mod:hook_safe(class_name, "_load_portrait_icon", _load_portrait_icon)
	mod:hook_safe(class_name, "_cb_set_player_icon", _cb_set_player_icon)
	mod:hook_safe(class_name, "_cb_unset_player_icon", _cb_unset_player_icon)
	mod:hook_safe(class_name, "_unload_portrait_icon", _unload_portrait_icon)
	mod:hook_safe(class_name, "_request_player_icon", _restrip_frame_layer)
	mod:hook_safe(class_name, "_cb_set_player_frame", _restrip_frame_layer)
	mod:hook_safe(class_name, "_unload_portrait_frame", _restrip_frame_layer)
	mod:hook_safe(class_name, "_set_shadowing_portrait", _set_shadowing_portrait)
end

for _, definition_path in ipairs(DEFINITION_PATHS) do
	mod:hook_require(definition_path, _add_profile_picture_passes)
end
