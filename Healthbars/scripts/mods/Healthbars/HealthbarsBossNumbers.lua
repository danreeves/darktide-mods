--- Numbers the bosses: in front of the name on a vanilla boss bar and on the boss's enemy tag.
-- A boss gets the lowest free number with its first bar and keeps it as long as it lives, also without the bar and in
-- a new HUD. A style has a text for the bar and an icon for the tag per number. Where it has none, both keep the
-- game's skull. Healthbars.lua calls this file from its hooks.

local mod = get_mod("Healthbars")

local rawget = rawget
local setmetatable = setmetatable
local type = type
local pairs = pairs
local string_sub = string.sub
local table_clear = table.clear
local table_index_of = table.index_of
local ScriptUnit_has_extension = ScriptUnit.has_extension

local BossNumbers = {
	-- Whether a style is on. Healthbars.lua reads it in every frame with a boss bar.
	shown = false,
}

--- What the game puts in front of a boss's name: its skull (U+E01E) and a space.
local SKULL_LETTER = "\238\128\158"
local SKULL = SKULL_LETTER .. " "
local SKULL_LENGTH = #SKULL

--- Side of the game's tag icon at full size, in UI units.
local TAG_ICON_SIZE = 64
--- The scanner's icons on a tag at full size, in UI units: the side of the square, and how far that moves right and
-- down. The symbols are small in their squares, the digits at the lower right and the Greek letters at the upper left.
-- This makes both equally tall and puts them where the skull was, just above the distance.
local DIGIT_FIT = { size = 112, shift_x = -21, shift_y = -18 }
local GREEK_FIT = { size = 98, shift_x = 13, shift_y = 7 }

--- The font of the bosses' names, and the game's bold font. The first has only two of the Greek capitals and draws the
-- others as a box, the second has them all.
local NAME_FONT = "machine_medium"
local GREEK_FONT = "content/ui/fonts/proxima_nova_bold"

--- By setting value, a style's symbols by number: `prefix` in front of the name and `icon` on the tag.
-- `fit` has the size and place of icons that need their own.
-- `extra_font` marks a style whose letters the font of the names lacks.
local STYLES = {
	digits = { fit = DIGIT_FIT },
	roman = {},
	greek = { fit = GREEK_FIT, extra_font = true },
}
--- The scanner has no icon for 9.
local NUM_DIGITS = 8
--- The presets have no icon for VI.
local ROMAN_NUMERALS = { "I", "II", "III", "IV", "V" }
local NUM_GREEK_LETTERS = 24

for i = 1, NUM_DIGITS do
	STYLES.digits[i] = {
		-- With the skull, as "3 Plague Ogryn" alone reads like three of them
		prefix = SKULL_LETTER .. i .. " ",
		icon = "content/ui/materials/backgrounds/scanner/scanner_map_" .. i,
	}
end

for i = 1, #ROMAN_NUMERALS do
	STYLES.roman[i] = {
		prefix = ROMAN_NUMERALS[i] .. " ",
		icon = "content/ui/materials/icons/presets/preset_" .. 20 + i,
	}
end

for i = 1, NUM_GREEK_LETTERS do
	STYLES.greek[i] = {
		-- The Greek capitals from U+0391 on. U+03A2, after the 17th, is no letter
		prefix = string.char(0xCE, 0x90 + (i <= 17 and i or i + 1)) .. " ",
		icon = string.format("content/ui/materials/backgrounds/scanner/scanner_map_greek_%02d", i),
	}
end

--- The style that is on, nil with the numbers off.
local style = nil

--- By boss unit: its number, and the boss extension that got it. Both outlive the HUD and a mods reload.
local numbers = setmetatable(mod:persistent_table("boss_numbers"), { __mode = "k" })
local owners = setmetatable(mod:persistent_table("boss_number_owners"), { __mode = "kv" })

--- Set by BossNumbers.configure.
local boss_elements, world_markers

--- Takes the functions that find the HUD elements.
-- func: get_boss_elements returns up to three boss elements, each or nil
-- func: get_world_markers returns the world marker element or nil
function BossNumbers.configure(get_boss_elements, get_world_markers)
	boss_elements, world_markers = get_boss_elements, get_world_markers
end

--- Whether set_greek_font put the bold font into the list.
local greek_font_added = false

--- Lets the font of the bosses' names fall back to the bold one, as the game does in Russian, or takes that back.
-- The game has one list of fonts per font name. It fills it anew when the fonts of a language are loaded, and mods that
-- add fonts can do that at any time.
-- bool: wanted
local function set_greek_font(wanted)
	if not wanted and not greek_font_added then
		return
	end

	local definition = Managers.font and Managers.font:data_by_type(NAME_FONT)
	local fonts = definition and definition.path

	if type(fonts) ~= "table" then
		return
	end

	local index = table_index_of(fonts, GREEK_FONT)

	if wanted then
		if index == -1 and Application.can_get_resource("slug", GREEK_FONT) then
			-- Before the last one, the font of the game's symbols, but never first
			table.insert(fonts, #fonts > 1 and #fonts or #fonts + 1, GREEK_FONT)
			greek_font_added = true
		end
	else
		if index ~= -1 then
			table.remove(fonts, index)
		end

		greek_font_added = false
	end
end

--- Returns a boss's number. It ends with the boss extension, as another enemy can get the same unit later.
-- param: unit
-- treturn: ?int
local function number_of(unit)
	local boss_extension = ScriptUnit_has_extension(unit, "boss_system")

	return boss_extension and owners[unit] == boss_extension and numbers[unit] or nil
end

--- Returns what bar and tag show for a unit. Only this function decides it, so the two always match.
-- Each icon is looked up once, when the first boss needs one: at a game start the packages are still loading.
-- param: unit
-- treturn: ?tab symbol, nil for the game's skull
local function symbol_of(unit)
	local number = style and number_of(unit)

	if not number then
		return nil
	end

	if not style.checked then
		style.checked = true

		for i = 1, #style do
			if not Application.can_get_resource("material", style[i].icon) then
				style[i] = false
			end
		end
	end

	return style[number] or nil
end

--- Returns whether an element has a bar for a unit.
-- tab: element boss element
-- param: unit
-- treturn: bool
local function has_bar(element, unit)
	local targets = element._active_targets_by_unit

	return targets ~= nil and targets[unit] ~= nil
end

local taken = {}

--- Gives a boss the lowest free number. A number is free once its boss is gone, or is dead and has no bar.
-- Only this element's bars count, as the game has the player's HUD or the spectator's, never both.
-- tab: element boss element with the boss's bar
-- param: unit
-- treturn: bool false for a boss that is gone, whose bar was left behind
local function give_number(element, unit)
	local boss_extension = ScriptUnit_has_extension(unit, "boss_system")

	if not boss_extension then
		return false
	end

	table_clear(taken)

	for other, number in pairs(numbers) do
		if number_of(other) and (HEALTH_ALIVE[other] or has_bar(element, other)) then
			taken[number] = true
		else
			numbers[other] = nil
			owners[other] = nil
		end
	end

	local number = 1

	while taken[number] do
		number = number + 1
	end

	numbers[unit] = number
	owners[unit] = boss_extension

	return true
end

--- Puts a symbol's prefix in front of a bar's name in place of the game's skull, or gives the game's name back.
-- A name that another mod changed since stays as it is, and one without the skull gets no symbol.
-- tab: target boss element's target
-- ?tab: symbol
local function number_name(target, symbol)
	local name = target.localized_display_name

	if target.healthbars_numbered_name ~= nil then
		if name == target.healthbars_numbered_name then
			name = target.healthbars_game_name
		end

		target.healthbars_numbered_name, target.healthbars_game_name = nil, nil
	end

	if symbol and type(name) == "string" and string_sub(name, 1, SKULL_LENGTH) == SKULL then
		target.healthbars_game_name = name
		name = symbol.prefix .. string_sub(name, SKULL_LENGTH + 1)
		target.healthbars_numbered_name = name
	end

	target.localized_display_name = name
end

--- Writes a boss's name on its bar.
-- ?tab: widget_group the bar's widgets
-- tab: target boss element's target
local function write_name(widget_group, target)
	local health = widget_group and widget_group.health
	local content = health and health.content

	if content then
		content.text = target.localized_display_name
	end
end

--- Keeps the right name on the bar of a boss that is dead. The game writes names only for living ones, and bars can
-- move to widgets that show another boss's name. A boss that was removed while alive can leave its bar behind, but its
-- number is free then. Healthbars.lua calls it in every frame with such a bar.
-- ?tab: widget_group the bar's widgets
-- tab: target boss element's target
function BossNumbers.update_dead_bar(widget_group, target)
	if target.healthbars_numbered_name ~= nil and not number_of(target.unit) then
		number_name(target, nil)
	end

	write_name(widget_group, target)
end

--- Matches the names on an element's bars to the numbers.
-- ?tab: element boss element
-- bool: give whether bosses without a number get one
-- treturn: bool whether one did
local function refresh_bars(element, give)
	local targets = element and element._active_targets_array
	local widget_groups = element and element._widget_groups

	if type(targets) ~= "table" or type(widget_groups) ~= "table" then
		return false
	end

	local num_targets = #targets
	local gave = false

	for i = 1, num_targets do
		local target = targets[i]
		local unit = target.unit

		if give and not number_of(unit) then
			gave = give_number(element, unit) or gave
		end

		number_name(target, symbol_of(unit))
		write_name(widget_groups[num_targets > 1 and i + 1 or i], target)
	end

	return gave
end

--- Gives the skull back to the names on an element's bars, also on the bars that no boss has now. The game leaves the
-- last name there, and shows it again when the bar of a dying boss moves to them.
-- ?tab: element boss element
-- tab: old_style style that wrote the names
local function clear_bars(element, old_style)
	local widget_groups = element and element._widget_groups

	if type(widget_groups) ~= "table" then
		return
	end

	for i = 1, #widget_groups do
		local widget_group = widget_groups[i]
		local health = widget_group and widget_group.health
		local content = health and health.content
		local text = content and content.text

		if type(text) == "string" then
			for number = 1, #old_style do
				local symbol = old_style[number]

				if symbol and string_sub(text, 1, #symbol.prefix) == symbol.prefix then
					content.text = SKULL .. string_sub(text, #symbol.prefix + 1)

					break
				end
			end
		end
	end
end

--- Sets the icon that a numbered tag's pass draws. A boss with several tags has its number on the first alone, which
-- is the one that has the distance text. Runs in the game's draw, once per pass and frame.
-- tab: content tag widget's content
-- treturn: bool whether it is the number's icon
local function pick_icon(content)
	if content.healthbars_number_icon ~= nil and not content.hide_cluster_label then
		content.healthbars_icon = content.healthbars_number_icon

		return true
	end

	content.healthbars_icon = content.icon

	return false
end

--- The same for a fitted icon, whose size and place follow those of the game's icon.
-- tab: content tag widget's content
-- ?tab: own_style style made by fitted_style, or the game's when a mod that wrapped this function still calls it on a
-- tag that has no such icon any more
local function pick_fitted_icon(content, own_style)
	local numbered = pick_icon(content)
	local game_style = own_style and own_style.healthbars_game_style

	if not game_style then
		return
	end

	local size, offset = own_style.size, own_style.offset
	local game_size, game_offset = game_style.size, game_style.offset

	if not game_size or not game_offset then
		return
	end

	local width, height = game_size[1], game_size[2]

	if numbered then
		local fit = own_style.healthbars_fit
		local scale_x, scale_y = width / TAG_ICON_SIZE, height / TAG_ICON_SIZE

		size[1], size[2] = fit.size * scale_x, fit.size * scale_y
		offset[1] = game_offset[1] + fit.shift_x * scale_x
		offset[2] = game_offset[2] + fit.shift_y * scale_y
	else
		size[1], size[2] = width, height
		offset[1], offset[2] = game_offset[1], game_offset[2]
	end

	offset[3] = game_offset[3]
end

--- Returns a pass style with its own size and offset, at first the game's. Everything else is read from the game's
-- style.
-- tab: game_style
-- tab: fit size and place of the icons
-- treturn: tab
local function fitted_style(game_style, fit)
	local size, offset = game_style.size, game_style.offset

	return setmetatable({
		healthbars_game_style = game_style,
		healthbars_fit = fit,
		size = size and { size[1], size[2] } or { 0, 0 },
		offset = offset and { offset[1], offset[2], offset[3] } or { 0, 0, 0 },
	}, { __index = game_style })
end

--- Shows a symbol's icon on a tag, or gives the game's icon back. The game keeps writing its own icon and never sees
-- ours. A pass with another mod's change function is left alone.
-- ?tab: widget tag widget
-- ?tab: symbol
local function set_tag_symbol(widget, symbol)
	local passes = widget and widget.passes
	local content = widget and widget.content
	local styles = widget and widget.style

	if not passes or not content or not styles then
		return
	end

	for i = 1, #passes do
		local pass = passes[i]

		if pass.value_id == "healthbars_icon" then
			pass.value_id = "icon"

			if pass.change_function == pass.healthbars_change_function then
				pass.change_function = nil
			end

			pass.healthbars_change_function = nil

			if pass.healthbars_style_id then
				styles[pass.style_id] = nil
				pass.style_id = pass.healthbars_style_id
				pass.healthbars_style_id = nil
			end
		end

		if symbol and pass.value_id == "icon" and pass.pass_type == "texture" and pass.change_function == nil then
			local game_style = styles[pass.style_id]

			pass.value_id = "healthbars_icon"
			pass.change_function = pick_icon

			if style.fit and game_style then
				local style_id = "healthbars_" .. pass.style_id

				styles[style_id] = fitted_style(game_style, style.fit)
				pass.healthbars_style_id = pass.style_id
				pass.style_id = style_id
				pass.change_function = pick_fitted_icon
			end

			pass.healthbars_change_function = pass.change_function
		end
	end

	-- Never nil while a pass draws it
	content.healthbars_icon = symbol and (content.icon or symbol.icon) or nil
	content.healthbars_number_icon = symbol and symbol.icon or nil
end

--- Returns whether a marker's data is an enemy, item or place tag's. rawget, as it can be a deleted object, which
-- errors on every field it doesn't have.
-- param: data marker's data
-- treturn: bool
local function is_tag_data(data)
	return type(data) == "table" and rawget(data, "tag_instance") ~= nil
end

--- Matches all tags to the numbers.
local function refresh_tags()
	local element = world_markers()
	local markers = element and element._markers

	if type(markers) ~= "table" then
		return
	end

	for i = 1, #markers do
		local marker = markers[i]

		if is_tag_data(marker.data) then
			set_tag_symbol(marker.widget, symbol_of(marker.unit))
		end
	end
end

--- Shows the number on a new tag, after the game made its marker. Runs without protection.
-- The marker is found by unit and data, as other mods can add markers at the same moment.
-- tab: element world marker element
-- param: unit marked unit
-- param: data marker's data
function BossNumbers.on_marker_added(element, unit, data)
	local symbol = is_tag_data(data) and symbol_of(unit)
	local markers = symbol and element._markers

	if type(markers) ~= "table" then
		return
	end

	for i = #markers, 1, -1 do
		local marker = markers[i]

		if marker.unit == unit and marker.data == data then
			set_tag_symbol(marker.widget, symbol)

			return
		end
	end
end

--- Numbers a boss that got a bar. A tag that was there first changes from the skull to the number.
-- tab: element boss element
-- param: unit
function BossNumbers.on_encounter_start(element, unit)
	-- Without a bar it waits for one, and the game starts it again then
	if not style or not has_bar(element, unit) then
		return
	end

	if style.extra_font then
		set_greek_font(true)
	end

	if refresh_bars(element, true) then
		refresh_tags()
	end
end

--- Turns a style on, or the numbers off, on every bar and tag that is there. No boss's number changes.
-- param: style_id value of the setting, or nil for off
function BossNumbers.set_style(style_id)
	local new_style = STYLES[style_id]

	set_greek_font(new_style ~= nil and new_style.extra_font == true)

	if new_style == style then
		return
	end

	local old_style = style
	local first, second, third = boss_elements()

	style = new_style
	BossNumbers.shown = new_style ~= nil

	if old_style then
		clear_bars(first, old_style)
		clear_bars(second, old_style)
		clear_bars(third, old_style)
	end

	refresh_bars(first, BossNumbers.shown)
	refresh_bars(second, BossNumbers.shown)
	refresh_bars(third, BossNumbers.shown)
	refresh_tags()
end

return BossNumbers
