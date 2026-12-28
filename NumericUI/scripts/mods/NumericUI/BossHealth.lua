local mod = get_mod("NumericUI")
local UIWidget = require("scripts/managers/ui/ui_widget")
local UIHudSettings = require("scripts/settings/ui/ui_hud_settings")

local math_min = math.min
local math_round = math.round
local ScriptUnit_has_extension = ScriptUnit.has_extension
local table_clone = table.clone
local table_merge_recursive = table.merge_recursive
local tostring = tostring

local text_size = 20
local text_width = 100
local padding = 10
--- Size vanilla shrinks the boss names to on the extra bars, which it adds from the third boss onwards.
local dynamic_text_size = 16

local text_style = {
	horizontal_alignment = "right",
	vertical_alignment = "center",
	text_horizontal_alignment = "left",
	text_vertical_alignment = "center",
	size = { text_width, text_size },
	font_size = text_size,
	font_type = "machine_medium",
	offset = { text_width + padding, 0, 100 },
	-- debug_draw_box = true,
}

local health_text_style = table_merge_recursive(table_clone(text_style), {
	text_color = {
		255,
		255,
		0,
		0,
	},
	offset = {
		[2] = -13,
	},
})

local toughness_text_style = table_merge_recursive(table_clone(text_style), {
	text_color = UIHudSettings.color_tint_secondary_1,
	offset = {
		[2] = -2,
	},
})

local left_health_text_style = table_merge_recursive(table_clone(health_text_style), {
	horizontal_alignment = "left",
	text_horizontal_alignment = "right",
	offset = { [1] = -(text_width + padding) },
})

local left_toughness_text_style = table_merge_recursive(table_clone(toughness_text_style), {
	horizontal_alignment = "left",
	text_horizontal_alignment = "right",
	offset = { [1] = -(text_width + padding) },
})

local dynamic_health_text_style = table_merge_recursive(table_clone(health_text_style), {
	size = { [2] = dynamic_text_size },
	font_size = dynamic_text_size,
	offset = { [2] = 0 },
})

local dynamic_toughness_text_style = table_merge_recursive(table_clone(toughness_text_style), {
	size = { [2] = dynamic_text_size },
	font_size = dynamic_text_size,
	offset = { [2] = 0 },
})

mod:hook_require("scripts/ui/hud/elements/boss_health/hud_element_boss_health_definitions", function(instance)
	instance.single_target_widget_definitions.health_text = UIWidget.create_definition({
		{
			value_id = "text",
			style_id = "text",
			pass_type = "text",
			value = "",
			style = health_text_style,
		},
	}, "health_bar")
	instance.single_target_widget_definitions.toughness_text = UIWidget.create_definition({
		{
			value_id = "text",
			style_id = "text",
			pass_type = "text",
			value = "",
			style = toughness_text_style,
		},
	}, "toughness_bar")

	instance.right_double_target_widget_definitions.health_text = UIWidget.create_definition({
		{
			value_id = "text",
			style_id = "text",
			pass_type = "text",
			value = "",
			style = health_text_style,
		},
	}, "health_bar")
	instance.right_double_target_widget_definitions.toughness_text = UIWidget.create_definition({
		{
			value_id = "text",
			style_id = "text",
			pass_type = "text",
			value = "",
			style = toughness_text_style,
		},
	}, "toughness_bar")

	instance.left_double_target_widget_definitions.health_text = UIWidget.create_definition({
		{
			value_id = "text",
			style_id = "text",
			pass_type = "text",
			value = "",
			style = left_health_text_style,
		},
	}, "health_bar")
	instance.left_double_target_widget_definitions.toughness_text = UIWidget.create_definition({
		{
			value_id = "text",
			style_id = "text",
			pass_type = "text",
			value = "",
			style = left_toughness_text_style,
		},
	}, "toughness_bar")

	-- Vanilla only takes health and toughness from this template when it adds an extra bar, so the update hook
	-- below adds these to each extra bar itself
	local right_side_widget_template = instance.right_side_widget_template

	if right_side_widget_template then
		right_side_widget_template.health_text = UIWidget.create_definition({
			{
				value_id = "text",
				style_id = "text",
				pass_type = "text",
				value = "",
				style = dynamic_health_text_style,
			},
		}, "extra_anchor_center")
		right_side_widget_template.toughness_text = UIWidget.create_definition({
			{
				value_id = "text",
				style_id = "text",
				pass_type = "text",
				value = "",
				style = dynamic_toughness_text_style,
			},
		}, "extra_anchor_center")
	end
end)

--- Returns a boss's Toughness values as synced to clients.
-- param: game_session game session
-- int: game_object_id game object id of the boss
-- treturn: number Toughness damage taken
-- treturn: number maximum Toughness
local function _get_network_values(game_session, game_object_id)
	local toughness_damage = GameSession.game_object_field(game_session, game_object_id, "toughness_damage")
	local max_toughness = GameSession.game_object_field(game_session, game_object_id, "toughness")

	return toughness_damage, max_toughness
end

--- Shows a number on a text widget, and redraws it only when the number changes.
-- ?tab: widget text widget
-- ?number: value number to show, nil for none
local function _set_number(widget, value)
	if not widget then
		return
	end

	local content = widget.content

	if content._numericui_value ~= value then
		content._numericui_value = value
		content.text = value and tostring(value) or ""
		widget.dirty = true
	end
end

--- Places a text widget next to a boss bar.
-- tab: text_widget text widget
-- tab: bar_widget bar's widget
-- bool: right_side whether the text goes to the right of the bar
local function _follow_bar(text_widget, bar_widget, right_side)
	local text_offset = text_widget.offset
	local bar_offset = bar_widget.offset
	local style = text_widget.style.text

	text_widget.scenegraph_id = bar_widget.scenegraph_id
	text_offset[1] = bar_offset[1]
	text_offset[2] = bar_offset[2]

	if right_side then
		style.horizontal_alignment = "right"
		style.text_horizontal_alignment = "left"
		style.offset[1] = text_width + padding
	else
		style.horizontal_alignment = "left"
		style.text_horizontal_alignment = "right"
		style.offset[1] = -(text_width + padding)
	end

	text_widget.dirty = true
end

--- Puts an extra bar's numbers next to it, on the side where they don't run into another bar.
-- tab: widget_group extra bar's widgets
-- string: anchor "left" or "right" for stacked bars, anything else for bars side by side
local function _layout_dynamic_numbers(widget_group, anchor)
	local health = widget_group.health
	local right_side

	if anchor == "left" then
		right_side = true
	elseif anchor == "right" then
		right_side = false
	else
		right_side = health.offset[1] >= 0
	end

	_follow_bar(widget_group.health_text, health, right_side)
	_follow_bar(widget_group.toughness_text, widget_group.toughness, right_side)
end

--- Creates the numbers of an extra bar, once for the life of the HUD.
-- tab: self boss health HUD element
-- tab: widget_group extra bar's widgets
-- int: widget_group_index index of the extra bar's widgets
local function _add_dynamic_numbers(self, widget_group, widget_group_index)
	local template = self._definitions.right_side_widget_template
	local health_text_definition = template and template.health_text

	if not health_text_definition then
		return
	end

	local name_suffix = "_dynamic_" .. (widget_group_index - 3)
	local health_text = self:_create_widget("health_text" .. name_suffix, health_text_definition)

	-- Tells the numbers made here from the static ones other mods copy into extra bars of their own. Kept on the
	-- content, because vanilla draws every value in the widget group as a widget.
	health_text.content._numericui_dynamic = true
	widget_group.health_text = health_text
	widget_group.toughness_text = self:_create_widget("toughness_text" .. name_suffix, template.toughness_text)

	_layout_dynamic_numbers(widget_group, self._additional_bars_anchor_point)
end

mod:hook_safe("HudElementBossHealth", "update", function(self)
	if not self._is_active or not mod.setting("show_boss_health_numbers") then
		return
	end

	local widget_groups = self._widget_groups
	local active_targets_array = self._active_targets_array
	local num_active_targets = #active_targets_array
	local num_health_bars = math_min(num_active_targets, self._max_health_bars)

	for i = 1, num_health_bars do
		local widget_group_index = num_active_targets > 1 and i + 1 or i
		local widget_group = widget_groups[widget_group_index]

		if widget_group then
			if not widget_group.health_text and widget_group_index > 3 then
				_add_dynamic_numbers(self, widget_group, widget_group_index)
			end

			local unit = active_targets_array[i].unit

			if ALIVE[unit] then
				-- Like vanilla, look the extensions up every frame: a dead boss stays ALIVE as a ragdoll after they
				-- are destroyed. Its bar empties and vanilla stops reading its health, so its number shows 0.
				local is_health_alive = HEALTH_ALIVE[unit]
				local health_extension = is_health_alive and ScriptUnit_has_extension(unit, "health_system")

				_set_number(
					widget_group.health_text,
					health_extension and math_round(health_extension:current_health()) or 0
				)

				-- Vanilla hides the Toughness bar for bosses without Toughness, ones that start depleted, and dead
				-- ones. While it shows it, vanilla has just read the same extension this frame.
				local toughness_extension = is_health_alive
					and widget_group.toughness.visible
					and ScriptUnit_has_extension(unit, "toughness_system")

				if toughness_extension then
					local current_toughness

					if toughness_extension.max_toughness then
						-- MinionToughnessExtension
						local max_toughness = toughness_extension:max_toughness()
						local toughness_damage = toughness_extension:toughness_damage()
						current_toughness = max_toughness - toughness_damage
					else
						-- MinionToughnessHuskExtension
						local toughness_damage, max_toughness =
							_get_network_values(toughness_extension._game_session, toughness_extension._game_object_id)
						current_toughness = max_toughness - toughness_damage
					end

					_set_number(widget_group.toughness_text, math_round(current_toughness))
				else
					_set_number(widget_group.toughness_text, nil)
				end
			else
				_set_number(widget_group.health_text, nil)
				_set_number(widget_group.toughness_text, nil)
			end
		end
	end
end)

--- Vanilla lays the extra bars out again whenever it adds one, or the anchor changes.
mod:hook_safe("HudElementBossHealth", "event_boss_hud_update_dynamic_bar_anchors", function(self)
	local widget_groups = self._widget_groups
	local anchor = self._additional_bars_anchor_point

	for i = 4, #widget_groups do
		local widget_group = widget_groups[i]
		local health_text = widget_group.health_text

		if health_text and health_text.content._numericui_dynamic then
			_layout_dynamic_numbers(widget_group, anchor)
		end
	end
end)
