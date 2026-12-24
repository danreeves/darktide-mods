local FEATURE_SETTING_SUFFIXES = {
	-- The heading of the enemy's settings, which holds no value.
	heading = "_settings",
	enabled = "_enabled",
	show_healthbar = "_show_healthbar",
	own_width = "_own_healthbar_width",
	width = "_healthbar_width",
	show_damage_numbers = "_show_damage_numbers",
	show_dps = "_show_dps",
	show_info_label = "_show_info_label",
	info_label_content = "_info_label_content",
	show_dots = "_show_dots",
	show_debuffs = "_show_debuffs",
}

local function setting_id(breed_name, feature_name)
	return breed_name .. FEATURE_SETTING_SUFFIXES[feature_name]
end

-- The switch in the General tab that turns a feature off for every enemy.
local GLOBAL_SETTING_IDS = {
	show_healthbar = "show_bar",
	own_width = "show_bar",
	width = "show_bar",
	show_damage_numbers = "show_damage_numbers",
	show_dps = "show_dps",
	show_info_label = "show_armour_type",
	info_label_content = "show_armour_type",
}

local is_global = {}

for _, global_id in pairs(GLOBAL_SETTING_IDS) do
	is_global[global_id] = true
end

-- Setting id -> the General tab's switch of the enemy feature it belongs to; false for any other setting.
local global_ids = {}

local function global_setting_id(id)
	local global_id = global_ids[id]

	if global_id == nil then
		global_id = false

		for feature_name, name in pairs(GLOBAL_SETTING_IDS) do
			local suffix = FEATURE_SETTING_SUFFIXES[feature_name]

			if id:sub(-#suffix) == suffix then
				global_id = name
			end
		end

		global_ids[id] = global_id
	end

	return global_id
end

-- Hides the enemies' switches of every feature that is off in the General tab, on DMF's options page. DMF hides
-- a setting only under its own parent's switch, so this runs after DMF has decided
-- (dmf/scripts/mods/dmf/modules/ui/options/mod_options.lua, dmf.update_mod_options_visibility).
-- `widget_set` is DMF's for this mod: its widgets and, under the same indices, their templates, whose
-- `hidden` the page's filter reads. The General tab's switches are marked as DMF marks a switch with
-- settings below it, so the page asks again when one changes. `get` reads a setting. Returns whether
-- it hid anything. A DMF without these fields hides nothing.
local function hide_unavailable(widget_set, mod_name, get)
	local widgets = widget_set and widget_set.widgets
	local templates = widget_set and widget_set.templates

	if type(widgets) ~= "table" or type(templates) ~= "table" then
		return false
	end

	local hid = false

	for i = 1, #widgets do
		local widget = widgets[i]
		local id, template = widget.setting_id, templates[widget.index]

		if id and template then
			if is_global[id] then
				template.controls_sub_widgets = true
				template.mod_name = mod_name
			end

			local global_id = global_setting_id(id)

			if global_id and not template.hidden and get(global_id) ~= true then
				template.hidden = true
				hid = true
			end
		end
	end

	return hid
end

return {
	hide_unavailable = hide_unavailable,
	setting_id = setting_id,
	schema_setting_id = "enemy_features_schema_version",
	schema_version = 2,
}
