-- Improved deployables
-- Description: Whether the Ammo Crates and Medical Crates the team carries would give their improved effect if placed
-- now, as with a Veteran's Field Improvisation, for the weapon HUD and the team panels to mark them.
local mod = get_mod("NumericUI")

local BuffSettings = require("scripts/settings/buff/buff_settings")

local buff_keywords = BuffSettings.keywords
local IMPROVED_AMMO_KEYWORD = buff_keywords.improved_ammo_pickups
local IMPROVED_MEDICAL_KEYWORD = buff_keywords.improved_medical_crate

-- The keyword that improves each carried deployable, by weapon template. Both only ever go in this slot.
local POCKETABLE_SLOT = "slot_pocketable"
local IMPROVED_KEYWORD_BY_TEMPLATE = {
	ammo_cache_pocketable = IMPROVED_AMMO_KEYWORD,
	medical_crate_pocketable = IMPROVED_MEDICAL_KEYWORD,
}

-- On a client, a teammate's buff extension only has the keywords the server syncs, which leave out the Medical Crate's.
-- Field Improvisation's passive grants both keywords, so a teammate with the synced Ammo Crate keyword and the talent's
-- passive improves Medical Crates as well. The Ammo Crate keyword alone can also come from an event buff, which leaves
-- Medical Crates as they are.
local INFER_MEDICAL_KEYWORD = not BuffSettings.network_synced_keywords[IMPROVED_MEDICAL_KEYWORD]
local HUSK_BUFF_EXTENSION = "PlayerHuskBuffExtension"
local FIELD_IMPROVISATION_BUFF = "veteran_better_deployables"

-- Every HUD asking within this many seconds gets the same answer
local REFRESH_INTERVAL = 0.25

local TINT_SETTING_BY_KEYWORD = {
	[IMPROVED_AMMO_KEYWORD] = "improved_ammo_crate_color",
	[IMPROVED_MEDICAL_KEYWORD] = "improved_medical_crate_color",
}
local TINT_COLOR_DEFAULT = { 255, 144, 238, 144 } -- ARGB, light_green

-- The crafting view's Consecrate icon, three upward chevrons. No HUD package has it and it has no package of its own.
-- Of the three crafting packages that list it, the modify view's is the smallest and part of the other two, so the HUD
-- loads that one, and only once it shows an improved crate.
local UPGRADE_ICON = "content/ui/materials/icons/crafting/upgrade_item"
local UPGRADE_ICON_PACKAGE = "packages/ui/views/crafting_mechanicus_modify_view/crafting_mechanicus_modify_view"
local UPGRADE_ICON_PACKAGE_REFERENCE = "NumericUI_upgrade_icon"

local improved_by_keyword = {
	[IMPROVED_AMMO_KEYWORD] = false,
	[IMPROVED_MEDICAL_KEYWORD] = false,
}
local refreshed_t = nil

-- Checks the players' side the way the game does when a crate is used: every player unit on it, downed and hogtied ones
-- included, through its buff keywords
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

-- The keyword that improves the deployable a slot holds, or nil for any other slot or item
mod.improved_deployable_keyword = function(slot_name, weapon_template)
	if slot_name == POCKETABLE_SLOT and weapon_template then
		return IMPROVED_KEYWORD_BY_TEMPLATE[weapon_template.name]
	end
end

-- Whether a deployable this keyword improves would give its improved effect if placed now. t is the HUD's time, and a t
-- from before the last check comes from a new clock.
mod.is_deployable_improved = function(keyword, t)
	if not refreshed_t or t < refreshed_t or t - refreshed_t >= REFRESH_INTERVAL then
		refreshed_t = t

		_refresh_team()
	end

	return improved_by_keyword[keyword]
end

-- The team changes with every mission, so the next HUD to ask checks it again
mod.reset_improved_deployables = function()
	refreshed_t = nil
	improved_by_keyword[IMPROVED_AMMO_KEYWORD] = false
	improved_by_keyword[IMPROVED_MEDICAL_KEYWORD] = false
end

-- The colour settings last found to be ARGB tables. mod.setting keeps one copy of a setting until settings change, so
-- a setting is only checked again once its table changes.
local valid_color_settings = {}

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

-- The colour of an improved deployable's icon. The HUD only takes its RGB, as vanilla owns the icon's alpha.
mod.improved_deployable_tint = function(keyword)
	return _setting_color(TINT_SETTING_BY_KEYWORD[keyword], TINT_COLOR_DEFAULT)
end

-- Whether the icon's package exists, checked the first time a HUD asks for it
local upgrade_icon_package_exists = nil
-- The package reference each HUD holds: hud -> load id
local upgrade_icon_load_ids = {}
-- Whether the icon was there once the HUD's package had loaded: hud -> boolean
local upgrade_icon_loaded = {}

-- The upgrade icon once it has loaded for this HUD, or nil until then, and for good if it can't load. The first call
-- loads it, and the HUD holds it until it has destroyed its renderer, so nothing it drew can outlive the icon.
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

-- Called once the HUD has destroyed its elements and its renderer
mod.release_upgrade_icon = function(hud)
	local load_id = upgrade_icon_load_ids[hud]

	upgrade_icon_loaded[hud] = nil

	if load_id then
		upgrade_icon_load_ids[hud] = nil
		Managers.package:release(load_id)
	end
end
