--- Decides whether the team's Ammo and Medical Crates would give their improved effect if placed now.
local mod = get_mod("NumericUI")

local BuffSettings = require("scripts/settings/buff/buff_settings")

local buff_keywords = BuffSettings.keywords
local IMPROVED_AMMO_KEYWORD = buff_keywords.improved_ammo_pickups
local IMPROVED_MEDICAL_KEYWORD = buff_keywords.improved_medical_crate

local POCKETABLE_SLOT = "slot_pocketable"
local IMPROVED_KEYWORD_BY_TEMPLATE = {
	ammo_cache_pocketable = IMPROVED_AMMO_KEYWORD,
	medical_crate_pocketable = IMPROVED_MEDICAL_KEYWORD,
}

--- Whether to infer the Medical Crate's keyword, which the server doesn't sync to clients.
-- Field Improvisation grants both, so a teammate with its passive and the synced Ammo Crate keyword has it.
local INFER_MEDICAL_KEYWORD = not BuffSettings.network_synced_keywords[IMPROVED_MEDICAL_KEYWORD]
local HUSK_BUFF_EXTENSION = "PlayerHuskBuffExtension"
local FIELD_IMPROVISATION_BUFF = "veteran_better_deployables"

local REFRESH_INTERVAL = 0.25

local TINT_SETTING_BY_KEYWORD = {
	[IMPROVED_AMMO_KEYWORD] = "improved_ammo_crate_color",
	[IMPROVED_MEDICAL_KEYWORD] = "improved_medical_crate_color",
}
local TINT_COLOR_DEFAULT = { 255, 144, 238, 144 } -- ARGB, light_green

--- The crafting view's Consecrate icon, and the smallest package that has it.
local UPGRADE_ICON = "content/ui/materials/icons/crafting/upgrade_item"
local UPGRADE_ICON_PACKAGE = "packages/ui/views/crafting_mechanicus_modify_view/crafting_mechanicus_modify_view"
local UPGRADE_ICON_PACKAGE_REFERENCE = "NumericUI_upgrade_icon"

local improved_by_keyword = {
	[IMPROVED_AMMO_KEYWORD] = false,
	[IMPROVED_MEDICAL_KEYWORD] = false,
}
local refreshed_t = nil

--- Checks the buff keywords of every player on the team, the way the game does when a crate is used.
local function _refresh_team()
	local ammo, medical = false, false
	local extension_manager = Managers.state.extension
	local side_system = extension_manager and extension_manager:system("side_system")
	local side = side_system and side_system:get_side_from_name(side_system:get_default_player_side_name())
	-- the array part only: player_units also maps every unit to its index
	local player_units = side and side.player_units

	if player_units then
		for i = 1, #player_units do
			local unit = player_units[i]
			local buff_extension = ALIVE[unit] and ScriptUnit.has_extension(unit, "buff_system")

			if buff_extension then
				local has_ammo_keyword = buff_extension:has_keyword(IMPROVED_AMMO_KEYWORD)

				if has_ammo_keyword then
					ammo = true
				end

				if not medical then
					if buff_extension:has_keyword(IMPROVED_MEDICAL_KEYWORD) then
						medical = true
					elseif
						INFER_MEDICAL_KEYWORD
						and has_ammo_keyword
						and buff_extension.__class_name == HUSK_BUFF_EXTENSION
					then
						-- the passives the server gave the teammate, from the same profile talents
						local talent_extension = ScriptUnit.has_extension(unit, "talent_system")

						if talent_extension and talent_extension:buff_template_tier(FIELD_IMPROVISATION_BUFF) then
							medical = true
						end
					end
				end

				if ammo and medical then
					break
				end
			end
		end
	end

	improved_by_keyword[IMPROVED_AMMO_KEYWORD] = ammo
	improved_by_keyword[IMPROVED_MEDICAL_KEYWORD] = medical
end

--- Returns the keyword that improves the deployable a slot holds.
-- string: slot_name inventory slot
-- tab: weapon_template weapon template in the slot
-- treturn: ?string nil for any other slot or item
mod.improved_deployable_keyword = function(slot_name, weapon_template)
	if slot_name == POCKETABLE_SLOT and weapon_template then
		return IMPROVED_KEYWORD_BY_TEMPLATE[weapon_template.name]
	end
end

--- Returns whether a deployable would give its improved effect if placed now.
-- string: keyword keyword that improves it
-- number: t HUD time
-- treturn: bool
mod.is_deployable_improved = function(keyword, t)
	if not refreshed_t or t < refreshed_t or t - refreshed_t >= REFRESH_INTERVAL then
		refreshed_t = t

		_refresh_team()
	end

	return improved_by_keyword[keyword]
end

--- Forgets the team's check, as the team changes with every mission.
mod.reset_improved_deployables = function()
	refreshed_t = nil
	improved_by_keyword[IMPROVED_AMMO_KEYWORD] = false
	improved_by_keyword[IMPROVED_MEDICAL_KEYWORD] = false
end

local valid_color_settings = {}

--- Returns a colour setting, or the default for anything but an ARGB table.
-- string: setting_id colour setting
-- tab: default_color ARGB colour
-- treturn: tab ARGB colour
local function _setting_color(setting_id, default_color)
	local color = mod.setting(setting_id)

	if color ~= nil and color == valid_color_settings[setting_id] then
		return color
	end

	-- anything but an ARGB table keeps the default colour
	if type(color) ~= "table" then
		return default_color
	end

	for i = 1, 4 do
		if type(color[i]) ~= "number" then
			return default_color
		end
	end

	valid_color_settings[setting_id] = color

	return color
end

--- Returns the colour of an improved deployable's icon, of which the HUD only takes the RGB.
-- string: keyword keyword that improves it
-- treturn: tab ARGB colour
mod.improved_deployable_tint = function(keyword)
	return _setting_color(TINT_SETTING_BY_KEYWORD[keyword], TINT_COLOR_DEFAULT)
end

local upgrade_icon_package_exists = nil
local upgrade_icon_load_ids = {}
local upgrade_icon_loaded = {}

--- Returns the upgrade icon once it has loaded for this HUD, which holds it until its renderer is destroyed.
-- ?tab: hud player HUD
-- treturn: ?string nil until then, and for good if it can't load
mod.upgrade_icon = function(hud)
	if not hud then
		return nil
	end

	local loaded = upgrade_icon_loaded[hud]

	if loaded ~= nil then
		return loaded and UPGRADE_ICON or nil
	end

	local load_id = upgrade_icon_load_ids[hud]

	if not load_id then
		if upgrade_icon_package_exists == nil then
			upgrade_icon_package_exists = Application.can_get_resource("package", UPGRADE_ICON_PACKAGE)
		end

		if not upgrade_icon_package_exists then
			return nil
		end

		load_id = Managers.package:load(UPGRADE_ICON_PACKAGE, UPGRADE_ICON_PACKAGE_REFERENCE)
		upgrade_icon_load_ids[hud] = load_id
	end

	if not Managers.package:has_loaded_id(load_id) then
		return nil
	end

	-- the icon itself too, in case a game update moves it out of the package, so the placeholder never draws instead
	loaded = Application.can_get_resource("material", UPGRADE_ICON)
	upgrade_icon_loaded[hud] = loaded

	return loaded and UPGRADE_ICON or nil
end

--- Releases a HUD's upgrade icon, once it has destroyed its elements and its renderer.
-- tab: hud player HUD
mod.release_upgrade_icon = function(hud)
	local load_id = upgrade_icon_load_ids[hud]

	upgrade_icon_loaded[hud] = nil

	if load_id then
		upgrade_icon_load_ids[hud] = nil
		Managers.package:release(load_id)
	end
end
