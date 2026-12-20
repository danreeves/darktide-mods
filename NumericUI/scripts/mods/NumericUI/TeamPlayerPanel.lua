local mod = get_mod("NumericUI")
local TEAM_HUD_DEF_PATH = "scripts/ui/hud/elements/team_player_panel/hud_element_team_player_panel_definitions"
local Ammo = require("scripts/utilities/ammo")
local MasterItems = require("scripts/backend/master_items")

local backups = mod:persistent_table("team_hud_backups")
backups.team_hud_definitions = backups.team_hud_definitions or mod:original_require(TEAM_HUD_DEF_PATH)
-- The definitions are the very table the require hook below edits, so vanilla's coherency icon is kept on its own
-- before the hook first replaces it, to put back while health and toughness text are both off
backups.coherency_indicator = backups.coherency_indicator
	or backups.team_hud_definitions.widget_definitions.coherency_indicator

local UIWidget = require("scripts/managers/ui/ui_widget")
local HudElementTeamPlayerPanelSettings =
	require("scripts/ui/hud/elements/team_player_panel/hud_element_team_player_panel_settings")
local UIHudSettings = require("scripts/settings/ui/ui_hud_settings")
local UIFontSettings = require("scripts/managers/ui/ui_font_settings")

local math_ceil = math.ceil
local math_clamp = math.clamp
local math_floor = math.floor
local math_min = math.min
local math_round = math.round
local string_format = string.format
local table_clone = table.clone
local table_merge_recursive = table.merge_recursive

local bar_size = HudElementTeamPlayerPanelSettings.size
local hud_body_font_setting_name = "hud_body"
local hud_body_font_settings = UIFontSettings[hud_body_font_setting_name]

local health_text_style = {
	horizontal_alignment = "left",
	font_size = 16,
	text_vertical_alignment = "center",
	text_horizontal_alignment = "right",
	vertical_alignment = "center",
	drop_shadow = true,
	font_type = "machine_medium",
	text_color = UIHudSettings.color_tint_main_2,
	offset = { 0, -2, 2 },
}

local tough_text_style = {
	horizontal_alignment = "left",
	font_size = 16,
	text_vertical_alignment = "center",
	text_horizontal_alignment = "right",
	vertical_alignment = "center",
	drop_shadow = true,
	font_type = "machine_medium",
	text_color = UIHudSettings.color_tint_main_2,
	offset = { 0, -6, 2 },
}

-- shared with the peril percent, which takes this slot for a Psyker with no ammo text to show
local ammo_text_style = {
	default_font_size = 16,
	font_size = 16,
	text_vertical_alignment = "center",
	text_horizontal_alignment = "left",
	vertical_alignment = "center",
	offset = { 80, -16, 3 },
	size = { bar_size[1] * 1.5, bar_size[2] },
	font_type = hud_body_font_settings.font_type,
	text_color = UIHudSettings.color_tint_main_2,
	default_text_color = UIHudSettings.color_tint_main_2,
}

local ability_bar_cooldown_color = Color.terminal_background_gradient_selected(255, true)
local ABILITY_TYPE = "combat_ability"

-- the ability bar is split into one segment per charge, spaced like vanilla's health bar wound segments and
-- budgeted like them: vanilla pre-creates 10 wound segments. Mortis Trials' Empowered perk alone takes a
-- 5 charge Skitarius to 7
local ABILITY_BAR_MAX_SEGMENTS = 10
local ABILITY_BAR_SEGMENT_SPACING = 4

-- segment style ids built once instead of every frame
local ability_bar_segment_ids = {}
local ability_bar_segment_background_ids = {}

for i = 1, ABILITY_BAR_MAX_SEGMENTS do
	ability_bar_segment_ids[i] = "segment_" .. i
	ability_bar_segment_background_ids[i] = "segment_background_" .. i
end

local AMMO_UPDATE_INTERVAL = 0.1

-- U+E021, the peril skull in Darktide's private-use glyph range, escaped so editors can't strip it again
local PERIL_ICON = "\238\128\161"

-- while the ammo text shows a gun's ammo, a smaller percent sits above the skull's column at the end of the bar,
-- over a smaller skull, so neither runs into the ammo text on the same line. Text wraps to its box, so the
-- percent gets a box wide enough for "100%", centred on the column
local PERIL_STACK_WIDTH = 20
local PERIL_STACK_TEXT_WIDTH = 60
local PERIL_STACK_LINE_HEIGHT = 12
local PERIL_STACK_TEXT_Y = -26
local PERIL_STACK_ICON_Y = -14
local PERIL_STACK_TEXT_FONT_SIZE = 12
local PERIL_STACK_ICON_FONT_SIZE = 14

-- The percent and skull colour for each peril threshold, set from the settings whenever the peril widget is defined.
-- Vanilla's colours until then, and for a setting that isn't an ARGB table
local peril_color_low = UIHudSettings.color_tint_main_2
local peril_color_moderate = UIHudSettings.color_tint_ammo_low
local peril_color_high = UIHudSettings.color_tint_ammo_medium
local peril_color_critical = UIHudSettings.color_tint_ammo_high

-- mod.setting keeps one copy of a colour setting until settings change, so the update can compare colours by table
local function setting_color(setting_id, fallback_color)
	local color = mod.setting(setting_id)

	if type(color) ~= "table" then
		return fallback_color
	end

	for i = 1, 4 do
		if type(color[i]) ~= "number" then
			return fallback_color
		end
	end

	return color
end

local GRENADE_ABILITY_TYPE = "grenade_ability"
local GRENADE_SLOT_NAME = "slot_grenade_ability"
local BLITZ_ICON_PACKAGE_REFERENCE = "NumericUI_team_blitz_icon"
-- the team panel definitions' own Blitz icon, loaded with the team panel's package
local THROWABLE_DEFAULT_ICON = "content/ui/materials/hud/icons/party_throwable"

-- A Sister Novitiate has no Blitz. Her Acts of Faith take the ability and Blitz slots, any two of six or none, and all
-- spend one Faith pool, the ability slot's. Her panel shows that pool as one bar and, in place of the Blitz icon, a half
-- circle of six segments, one per Act in the order they sit on the talent tree's arc, left to right. A picked Act's
-- segment is lit in its slot's colour and the others are dimmed, so Faith never changes it
local SISTER_ARCHETYPE_NAME = "dauntless"
local ACT_NUMBERS = {
	dauntless_holy_grenade = 1,
	dauntless_whip = 2,
	dauntless_banner = 3,
	dauntless_buff_drone = 4,
	dauntless_prayer = 5,
	dauntless_syringe = 6,
}
local NUM_ACTS = 6
-- The segments are squares rotated to point away from the arc's centre, on a half ring as wide as the Blitz icon and
-- centred on its row. The arc's centre is measured from the Blitz icon's top left, the radius to a segment's middle
local ACT_ARC_MATERIAL = "content/ui/materials/backgrounds/default_square"
local ACT_ARC_CENTER_X = 8
local ACT_ARC_CENTER_Y = 11.5
local ACT_ARC_RADIUS = 5.5
local ACT_ARC_SEGMENT_LENGTH = 5
local ACT_ARC_SEGMENT_WIDTH = 2.3
-- the Ability slot's Act takes the yellow of the panel's ability bar and number and of her Faith bar, the Blitz slot's
-- Act the white of the Blitz icon and Blitz count
local ACT_ARC_ABILITY_COLOR = UIHudSettings.color_tint_secondary_1
local ACT_ARC_BLITZ_COLOR = UIHudSettings.color_tint_main_1
local ACT_ARC_EMPTY_COLOR = {
	150,
	UIHudSettings.color_tint_main_3[2],
	UIHudSettings.color_tint_main_3[3],
	UIHudSettings.color_tint_main_3[4],
}
-- every segment casts a dark copy 1px down and right, as vanilla's HUD icons do, so the dimmed ones still show on a
-- bright background
local ACT_ARC_SHADOW_OFFSET = 1
local ACT_ARC_SHADOW_COLOR = { 170, 0, 0, 0 }
local act_arc_style_ids = {}

for i = 1, NUM_ACTS do
	act_arc_style_ids[i] = "act_" .. i
end

local FAITH_BAR_COLOR = UIHudSettings.color_tint_secondary_1

-- the Blitz charge count sits in the bottom-right corner of vanilla's 16px Blitz icon. It is right-aligned to end
-- in the gap before the ammo icon, so a two-digit count (Assail, throwing knives) grows over the Blitz icon instead
local BLITZ_CHARGES_RIGHT_X = 20
local BLITZ_CHARGES_WIDTH = 24

-- The count sits on the icon's strokes, and the engine's text only has a single drop shadow, so a dark copy is drawn
-- 1px off in each of the eight directions behind it, outlining every digit. A detailed Blitz icon gets the same outline
local OUTLINE_OFFSETS = {
	{ -1, -1 },
	{ 0, -1 },
	{ 1, -1 },
	{ -1, 0 },
	{ 1, 0 },
	{ -1, 1 },
	{ 0, 1 },
	{ 1, 1 },
}
local BLITZ_CHARGES_OUTLINE_COLOR = { 120, 0, 0, 0 }
local BLITZ_ICON_OUTLINE_COLOR = { 120, 0, 0, 0 }
-- Detailed icons are drawn for the weapon HUD's 84px slot and lose fine detail at vanilla's 16px, like the burst inside
-- the frag grenade, so they're drawn a little bigger, centred on vanilla's icon. Vanilla's own icons keep their size
local BLITZ_ICON_DETAILED_SIZE = 20
-- a two-digit count ends where vanilla's ammo icon starts, and the ammo icon has room before the pickup icons
local BLITZ_CHARGES_AMMO_ICON_SHIFT = 3

-- The upgrade icon on an improved Ammo or Medical Crate looks like the Blitz charge count does on the Blitz icon: in
-- the bottom-right corner of vanilla's 16px pocketable icon, its chevrons as tall as a digit and ending where a digit
-- ends, in the icon's colour and with the same dark outline. Its 12px box is the count's box, 6px below the icon's top;
-- the chevrons fill 48 x 78 of the icon's 128 x 128, centred, and a digit ends 0.5px inside the count's box (measured
-- in game). X is from the pocketable icon's left edge, as the count's is from the Blitz icon's.
local POCKETABLE_SLOT_NAME = "slot_pocketable"
local POCKETABLE_UPGRADE_ICON_SIZE = 12
local POCKETABLE_UPGRADE_ICON_X = BLITZ_CHARGES_RIGHT_X - 0.5 - POCKETABLE_UPGRADE_ICON_SIZE * (128 - 40) / 128
local POCKETABLE_UPGRADE_ICON_Y = 6
local POCKETABLE_UPGRADE_ICON_OUTLINE_COLOR = { 120, 0, 0, 0 }

-- NumericUI's coherency icon ends 54px past the bar, clear of the health and toughness numbers. With neither shown,
-- vanilla's icon stays, 20px closer to the bar
local COHERENCY_INDICATOR_X = 54

-- Golden health ("+N") sits on the health text's row, just past the coherency icon. Next to NumericUI's icon the whole
-- widget is shifted GOLDEN_HEALTH_TEXT_X, and next to vanilla's that much less as the icon sits closer, so the gap stays
-- the same. Vanilla fills it in, and on every change moves its number to 68 (below 10) or 76 (10 and up) past the end
-- of the bar. Centred in a fixed box, that step keeps the number's left edge within half a digit from 1 to 100, so it
-- never runs into the "+". The whole widget is shifted, since vanilla owns the number's offset
local GOLDEN_HEALTH_TEXT_X = 24
local GOLDEN_HEALTH_NUMBER_WIDTH = 40
local GOLDEN_HEALTH_PLUS_X = 42

-- The x offset of the coherency icon a panel draws, which the golden health follows. Falls back to NumericUI's own,
-- where golden health has always sat, should a game update change vanilla's icon
local function coherency_indicator_x(definition)
	local style = definition and definition.style and definition.style.texture
	local offset = style and style.offset

	return offset and offset[1] or COHERENCY_INDICATOR_X
end

-- With proportional_golden_health_bar on, golden health on your own and your teammates' panels is a gold strip over the
-- top half of the health bar instead of vanilla's gold fill. It is split like vanilla's wound segments, at most 10 of
-- them 4 apart, and sits above all of their passes (up to z 5)
local PERSONAL_HUD_DEF_PATH =
	"scripts/ui/hud/elements/personal_player_panel/hud_element_personal_player_panel_definitions"
local GOLDEN_HEALTH_COLOR = UIHudSettings.color_tint_10
-- vanilla's normal health fill colour
local HEALTH_FILL_COLOR = UIHudSettings.color_tint_main_1
local GOLDEN_HEALTH_BAR_MAX_SEGMENTS = 10
local GOLDEN_HEALTH_BAR_SEGMENT_SPACING = 4
local GOLDEN_HEALTH_BAR_Z = 6
-- vanilla treats any golden health above 0 as present, so a positive amount never rounds to nothing
local GOLDEN_HEALTH_BAR_MIN_WIDTH = 2
local golden_health_bar_segment_ids = {}

for i = 1, GOLDEN_HEALTH_BAR_MAX_SEGMENTS do
	golden_health_bar_segment_ids[i] = "segment_" .. i
end

-- The colours golden_health_bar_color offers for the strip and the "+N" golden health text. The game's gold is about as
-- bright as the white health fill, so the warm gold, the game's golden_rod, is the default. A custom colour that isn't
-- an ARGB table falls back to it
local GOLDEN_HEALTH_BAR_COLORS = {
	vanilla = GOLDEN_HEALTH_COLOR,
	darker = { 255, 147, 146, 81 },
	warm = { 255, 218, 165, 32 },
}

local function golden_health_bar_color()
	local choice = mod.setting("golden_health_bar_color")

	if choice == "custom" then
		return setting_color("golden_health_bar_custom_color", GOLDEN_HEALTH_BAR_COLORS.warm)
	end

	return GOLDEN_HEALTH_BAR_COLORS[choice] or GOLDEN_HEALTH_BAR_COLORS.warm
end

-- The strip's definition for a panel's definitions, hidden until the update shows it. One pass per possible wound
-- segment, half as tall as the panel's health bar, in the chosen colour; the update lays out as many as the player has.
-- Built here, as the team definitions hook is close to LuaJIT's limit of 60 upvalues
local function golden_health_bar_definition(definitions)
	local height = definitions.scenegraph_definition.bar.size[2] / 2
	local color = golden_health_bar_color()
	local passes = {}

	for i = 1, GOLDEN_HEALTH_BAR_MAX_SEGMENTS do
		passes[i] = {
			value = "content/ui/materials/backgrounds/default_square",
			style_id = golden_health_bar_segment_ids[i],
			pass_type = "texture",
			style = {
				vertical_alignment = "top",
				horizontal_alignment = "left",
				offset = { 0, 0, GOLDEN_HEALTH_BAR_Z },
				size = { 0, height },
				color = color,
				visible = i == 1,
			},
		}
	end

	return UIWidget.create_definition(passes, "bar", { visible = false })
end

-- Vanilla colours a player's health fill gold on every segment redraw while they have golden health, passing this very
-- table. A panel with the strip gets this in place of the class's method: it costs nothing between redraws and leaves
-- vanilla's golden health value alone for the "+N" text and other mods. Gold goes through while NumericUI is disabled,
-- and on a panel that ended up without the strip
local function apply_color_values_without_golden_health(self, destination_color, target_color, include_alpha)
	if target_color == GOLDEN_HEALTH_COLOR and self._numericui_golden_health_bar and mod:is_enabled() then
		target_color = HEALTH_FILL_COLOR
	end

	return getmetatable(self)._apply_color_values(self, destination_color, target_color, include_alpha)
end

-- Before a panel's init: decided once per panel, like the strip's widget, as a settings change recreates the HUD. A
-- panel created while NumericUI is disabled has the widget but not this, and keeps vanilla's gold fill. Before init, so
-- a mod hooking the instance in init wraps it, and another mod's own instance method is left alone
local function take_over_golden_health_fill(self)
	if mod.setting("proportional_golden_health_bar") and rawget(self, "_apply_color_values") == nil then
		self._apply_color_values = apply_color_values_without_golden_health
		self._numericui_golden_health_bar = true
		self._numericui_golden_health_color = golden_health_bar_color()
	end
end

-- After a panel's init. After a mods reload DMF stops rebuilding the definitions, so the strip's widget can be missing
-- although the setting is on, and then the panel keeps vanilla's gold fill. For the same reason the strip takes the
-- panel's colour here rather than the one its definition was built with. The "+N" text's plus sign is found by its
-- value, as vanilla's own panel gives its style a generated id
local function set_up_golden_health_bar(self)
	if not self._numericui_golden_health_bar then
		return
	end

	local widgets_by_name = self._widgets_by_name
	local widget = widgets_by_name.numeric_ui_golden_health_bar

	if not widget then
		self._numericui_golden_health_bar = nil

		if rawget(self, "_apply_color_values") == apply_color_values_without_golden_health then
			self._apply_color_values = nil
		end

		return
	end

	local color = self._numericui_golden_health_color
	local style = widget.style

	for i = 1, GOLDEN_HEALTH_BAR_MAX_SEGMENTS do
		style[golden_health_bar_segment_ids[i]].color = color
	end

	local text_widget = widgets_by_name.golden_health_text
	local passes = text_widget and text_widget.passes

	if passes then
		for i = 1, #passes do
			local pass = passes[i]

			if pass.value_id == "plus_sign" then
				self._numericui_golden_health_plus_style = text_widget.style[pass.style_id]
			end
		end
	end
end

-- Copies a colour's channels from first_channel on (1 with alpha, 2 without), returning whether any changed
local function set_color_channels(target, color, first_channel)
	local changed = false

	for i = first_channel, 4 do
		if target[i] ~= color[i] then
			target[i] = color[i]
			changed = true
		end
	end

	return changed
end

-- A teammate's Whip Into Frenzy stacks (WhipIntoFrenzy.lua) sit just past the end of the toughness bar, centred between
-- the player name's baseline (-29) and the toughness number's digits (from -8.6), so long names' descenders stay clear:
-- the icon at x 185..199, y -26..-12, in vanilla's buff frame scaled with it (box x 181..203, y -30..-8, its visible
-- ring hugging the icon), and the count right of the icon. The buff is drawn the way vanilla's buff bar draws an active
-- one (hud_element_player_buffs_definitions.lua: a 38px icon in a 59px frame, the frame on top in the HUD's text
-- colour). A Psyker's stacked peril percent ends at about 184; "~3" ends at about 214, at TalentUI's teammate weapons in
-- their default position (213), where NumericUI's coherency icon already reaches
local WHIP_STACKS_ICON_X = 185
local WHIP_STACKS_Y = -26
local WHIP_STACKS_ICON_SIZE = 14
local WHIP_STACKS_FRAME_SIZE = 22
local WHIP_STACKS_FRAME_INSET = (WHIP_STACKS_FRAME_SIZE - WHIP_STACKS_ICON_SIZE) / 2
local WHIP_STACKS_TEXT_X = WHIP_STACKS_ICON_X + WHIP_STACKS_ICON_SIZE + 2
local WHIP_STACKS_TEXT_WIDTH = 30
local WHIP_STACKS_FONT_SIZE = 12
local BUFF_ICON_MATERIAL = "content/ui/materials/icons/buffs/hud/buff_container_with_background"
local BUFF_FRAME_MATERIAL = "content/ui/materials/icons/buffs/hud/buff_frame_with_opacity"
-- the icon's timer moves in steps of 1/200, every 0.05 s of a 10 s stack: a fraction of a pixel on the icon, and the
-- retained widget is redrawn 20 times a second instead of every frame
local WHIP_STACKS_PROGRESS_STEPS = 200

-- Hidden until the update shows it, with the icon and frame passes hidden until set_up_whip_stacks_icon finds them
-- loaded. Built here, as the team definitions hook is close to LuaJIT's limit of 60 upvalues
local function whip_stacks_definition()
	local icon, gradient_map = mod.whip_buff_icon()
	local passes = {
		{
			value_id = "text",
			style_id = "text",
			pass_type = "text",
			value = "",
			style = {
				font_size = WHIP_STACKS_FONT_SIZE,
				text_vertical_alignment = "center",
				text_horizontal_alignment = "left",
				vertical_alignment = "top",
				horizontal_alignment = "left",
				offset = { WHIP_STACKS_TEXT_X, WHIP_STACKS_Y, 5 },
				size = { WHIP_STACKS_TEXT_WIDTH, WHIP_STACKS_ICON_SIZE },
				font_type = hud_body_font_settings.font_type,
				text_color = UIHudSettings.color_tint_main_2,
				drop_shadow = true,
			},
		},
	}

	if icon and gradient_map then
		passes[2] = {
			value = BUFF_ICON_MATERIAL,
			style_id = "icon",
			pass_type = "texture",
			style = {
				visible = false,
				vertical_alignment = "top",
				horizontal_alignment = "left",
				size = { WHIP_STACKS_ICON_SIZE, WHIP_STACKS_ICON_SIZE },
				offset = { WHIP_STACKS_ICON_X, WHIP_STACKS_Y, 3 },
				color = { 255, 255, 255, 255 },
				material_values = {
					talent_icon = icon,
					gradient_map = gradient_map,
					progress = 1,
					opacity = 1,
				},
			},
		}
		passes[3] = {
			value = BUFF_FRAME_MATERIAL,
			style_id = "frame",
			pass_type = "texture",
			style = {
				visible = false,
				vertical_alignment = "top",
				horizontal_alignment = "left",
				size = { WHIP_STACKS_FRAME_SIZE, WHIP_STACKS_FRAME_SIZE },
				offset = {
					WHIP_STACKS_ICON_X - WHIP_STACKS_FRAME_INSET,
					WHIP_STACKS_Y - WHIP_STACKS_FRAME_INSET,
					4,
				},
				color = UIHudSettings.color_tint_main_2,
				material_values = {
					opacity = 1,
				},
			},
		}
	end

	return UIWidget.create_definition(passes, "toughness_bar", { visible = false })
end

-- After a panel's init. Buff icons come with the HUD's buff bar package, which stays loaded for the whole mission. The
-- definitions are built where that may not hold (after a mods reload outside a mission DMF stops rebuilding them), so
-- each panel checks for itself; a texture pass without its material or textures would draw nothing at best
local function set_up_whip_stacks_icon(widget)
	local style = widget.style
	local icon_style = style.icon

	if not icon_style then
		return
	end

	local material_values = icon_style.material_values

	icon_style.visible = Application.can_get_resource("material", BUFF_ICON_MATERIAL)
		and Application.can_get_resource("texture", material_values.talent_icon)
		and Application.can_get_resource("texture", material_values.gradient_map)
		or false
	style.frame.visible = icon_style.visible and Application.can_get_resource("material", BUFF_FRAME_MATERIAL)
end

-- NumericUI's team panel numbers that vanilla's _set_dead doesn't hide. The ability cooldown widgets hide
-- themselves in update_numericui_ability_cd
local COMBAT_WIDGET_NAMES = { "health_text", "toughness_text", "numeric_ui_ammo_text", "numeric_ui_peril_icon" }

mod:hook_require(TEAM_HUD_DEF_PATH, function(instance)
	if mod.setting("health_text") or mod.setting("toughness_text") then
		instance.widget_definitions.coherency_indicator = UIWidget.create_definition({
			{
				value = "content/ui/materials/hud/icons/party_cohesion",
				style_id = "texture",
				pass_type = "texture",
				style = {
					vertical_alignment = "bottom",
					horizontal_alignment = "right",
					size = { 24, 24 },
					offset = { COHERENCY_INDICATOR_X, 0, 8 },
					color = UIHudSettings.color_tint_main_1,
				},
			},
		}, "bar")
	else
		instance.widget_definitions.coherency_indicator = backups.coherency_indicator
	end

	if mod.setting("ability_cd_text") then
		instance.widget_definitions.ability_text = UIWidget.create_definition({
			{
				value_id = "text",
				style_id = "text",
				pass_type = "text",
				value = "",
				style = table_merge_recursive(table_clone(tough_text_style), {
					text_color = UIHudSettings.color_tint_secondary_1,
					default_color = UIHudSettings.color_tint_secondary_1,
					dimmed_color = UIHudSettings.color_tint_secondary_3,
					offset = { 28, 22 },
					character_spacing = 0.05,
				}),
			},
		}, "toughness_bar")
	else
		instance.widget_definitions.ability_text = nil
	end

	if mod.setting("ability_cd_bar") then
		local ability_bar_passes = {}

		-- one fill and one background pass per segment; unused segments are hidden when laid out
		for i = 1, ABILITY_BAR_MAX_SEGMENTS do
			ability_bar_passes[i * 2 - 1] = {
				value = "content/ui/materials/backgrounds/default_square",
				style_id = ability_bar_segment_ids[i],
				pass_type = "texture",
				style = {
					vertical_alignment = "center",
					horizontal_alignment = "left",
					offset = { 0, 20, 4 },
					size = { bar_size[1], 3 },
					color = UIHudSettings.color_tint_secondary_1,
					visible = i == 1,
				},
			}
			ability_bar_passes[i * 2] = {
				value = "content/ui/materials/backgrounds/default_square",
				style_id = ability_bar_segment_background_ids[i],
				pass_type = "texture",
				style = {
					vertical_alignment = "center",
					horizontal_alignment = "left",
					offset = { 0, 20, 0 },
					size = { bar_size[1], 2 },
					color = UIHudSettings.color_tint_0,
					visible = i == 1,
				},
			}
		end

		instance.widget_definitions.ability_bar = UIWidget.create_definition(ability_bar_passes, "toughness_bar")
	else
		instance.widget_definitions.ability_bar = nil
	end

	if mod.setting("peril_text") or mod.setting("peril_icon") then
		peril_color_low = setting_color("peril_color_low", UIHudSettings.color_tint_main_2)
		peril_color_moderate = setting_color("peril_color_moderate", UIHudSettings.color_tint_ammo_low)
		peril_color_high = setting_color("peril_color_high", UIHudSettings.color_tint_ammo_medium)
		peril_color_critical = setting_color("peril_color_critical", UIHudSettings.color_tint_ammo_high)

		local peril_icon_style = {
			font_size = 18,
			text_vertical_alignment = "center",
			text_horizontal_alignment = "right",
			vertical_alignment = "top",
			horizontal_alignment = "left",
			offset = { 0, -22, 3 },
			size = { bar_size[1], 18 },
			font_type = "machine_medium",
			text_color = UIHudSettings.color_tint_alert_2,
		}
		local column_x = bar_size[1] - PERIL_STACK_WIDTH
		local peril_icon_stacked_style = table_merge_recursive(table_clone(peril_icon_style), {
			font_size = PERIL_STACK_ICON_FONT_SIZE,
			text_horizontal_alignment = "center",
			offset = { column_x, PERIL_STACK_ICON_Y },
			size = { PERIL_STACK_WIDTH, PERIL_STACK_LINE_HEIGHT },
		})
		local peril_text_style = {
			font_size = PERIL_STACK_TEXT_FONT_SIZE,
			text_vertical_alignment = "center",
			text_horizontal_alignment = "center",
			vertical_alignment = "top",
			horizontal_alignment = "left",
			offset = { column_x + (PERIL_STACK_WIDTH - PERIL_STACK_TEXT_WIDTH) / 2, PERIL_STACK_TEXT_Y, 3 },
			size = { PERIL_STACK_TEXT_WIDTH, PERIL_STACK_LINE_HEIGHT },
			font_type = hud_body_font_settings.font_type,
			text_color = UIHudSettings.color_tint_main_2,
		}

		-- the update fills in whichever passes match the current layout and leaves the others empty
		instance.widget_definitions.numeric_ui_peril_icon = UIWidget.create_definition({
			{
				value_id = "icon_text",
				style_id = "icon_text",
				pass_type = "text",
				value = "",
				visible = false,
				style = peril_icon_style,
			},
			{
				value_id = "icon_text_stacked",
				style_id = "icon_text_stacked",
				pass_type = "text",
				value = "",
				style = peril_icon_stacked_style,
			},
			{
				value_id = "peril_text",
				style_id = "peril_text",
				pass_type = "text",
				value = "",
				style = peril_text_style,
			},
			{
				value_id = "peril_ammo_slot_text",
				style_id = "peril_ammo_slot_text",
				pass_type = "text",
				value = "",
				style = table_clone(ammo_text_style),
			},
		}, "toughness_bar")
	else
		instance.widget_definitions.numeric_ui_peril_icon = nil
	end

	if mod.setting("ammo_text") then
		instance.widget_definitions.numeric_ui_ammo_text = UIWidget.create_definition({
			{
				value_id = "text",
				style_id = "text",
				pass_type = "text",
				value = "",
				style = table_clone(ammo_text_style),
			},
		}, "toughness_bar")
	else
		instance.widget_definitions.numeric_ui_ammo_text = nil
	end

	if mod.setting("blitz_charges_text") then
		local text_style = {
			font_size = 11,
			text_vertical_alignment = "center",
			text_horizontal_alignment = "right",
			vertical_alignment = "top",
			horizontal_alignment = "left",
			offset = { BLITZ_CHARGES_RIGHT_X - BLITZ_CHARGES_WIDTH, -16, 5 },
			size = { BLITZ_CHARGES_WIDTH, 12 },
			font_type = hud_body_font_settings.font_type,
			text_color = UIHudSettings.color_tint_main_1,
		}
		local passes = {}

		-- every pass shows the same content.text
		for i = 1, #OUTLINE_OFFSETS do
			local outline_offset = OUTLINE_OFFSETS[i]

			passes[i] = {
				value_id = "text",
				style_id = "outline_" .. i,
				pass_type = "text",
				value = "",
				style = table_merge_recursive(table_clone(text_style), {
					offset = { text_style.offset[1] + outline_offset[1], text_style.offset[2] + outline_offset[2], 4 },
					text_color = BLITZ_CHARGES_OUTLINE_COLOR,
				}),
			}
		end

		passes[#passes + 1] = {
			value_id = "text",
			style_id = "text",
			pass_type = "text",
			value = "",
			style = text_style,
		}

		instance.widget_definitions.numeric_ui_blitz_charges = UIWidget.create_definition(passes, "toughness_bar")
	else
		instance.widget_definitions.numeric_ui_blitz_charges = nil
	end

	if mod.setting("blitz_hud_icon") then
		-- dark copies of the Blitz icon around and below vanilla's, sized for the detailed icons they outline
		local icon_style = instance.widget_definitions.throwable.style.texture
		local icon_x, icon_y, icon_z = unpack(icon_style.offset)
		local grow_x = (BLITZ_ICON_DETAILED_SIZE - icon_style.size[1]) / 2
		local grow_y = (BLITZ_ICON_DETAILED_SIZE - icon_style.size[2]) / 2
		local passes = {}

		for i = 1, #OUTLINE_OFFSETS do
			local outline_offset = OUTLINE_OFFSETS[i]

			passes[i] = {
				value_id = "texture",
				style_id = "outline_" .. i,
				pass_type = "texture",
				value = THROWABLE_DEFAULT_ICON,
				style = {
					horizontal_alignment = icon_style.horizontal_alignment,
					vertical_alignment = icon_style.vertical_alignment,
					size = { BLITZ_ICON_DETAILED_SIZE, BLITZ_ICON_DETAILED_SIZE },
					offset = { icon_x - grow_x + outline_offset[1], icon_y - grow_y + outline_offset[2], icon_z - 1 },
					color = BLITZ_ICON_OUTLINE_COLOR,
				},
			}
		end

		instance.widget_definitions.numeric_ui_blitz_icon_outline = UIWidget.create_definition(passes, "toughness_bar")
	else
		instance.widget_definitions.numeric_ui_blitz_icon_outline = nil
	end

	-- A Sister Novitiate's Act arc, hidden until a Sister's panel shows it. The engine turns a rotated texture counter-
	-- clockwise around its pivot, so a segment turned by its angle on the arc points away from the arc's centre
	if mod.setting("acts_of_faith_arc") then
		local icon_style = instance.widget_definitions.throwable.style.texture
		local center_x = icon_style.offset[1] + ACT_ARC_CENTER_X
		local center_y = icon_style.offset[2] + ACT_ARC_CENTER_Y
		local half_length = ACT_ARC_SEGMENT_LENGTH / 2
		local half_width = ACT_ARC_SEGMENT_WIDTH / 2
		local passes = {}

		for i = 1, NUM_ACTS do
			-- the middle of the i-th of six equal parts of the half circle, from the left
			local angle = math.pi * (1 - (i - 0.5) / NUM_ACTS)
			local x = center_x + ACT_ARC_RADIUS * math.cos(angle) - half_length
			local y = center_y - ACT_ARC_RADIUS * math.sin(angle) - half_width

			passes[i] = {
				value = ACT_ARC_MATERIAL,
				style_id = act_arc_style_ids[i],
				pass_type = "rotated_texture",
				style = {
					horizontal_alignment = icon_style.horizontal_alignment,
					vertical_alignment = icon_style.vertical_alignment,
					size = { ACT_ARC_SEGMENT_LENGTH, ACT_ARC_SEGMENT_WIDTH },
					offset = { x, y, icon_style.offset[3] },
					pivot = { half_length, half_width },
					angle = angle,
					color = ACT_ARC_EMPTY_COLOR,
				},
			}
			passes[NUM_ACTS + i] = {
				value = ACT_ARC_MATERIAL,
				style_id = "act_shadow_" .. i,
				pass_type = "rotated_texture",
				style = {
					horizontal_alignment = icon_style.horizontal_alignment,
					vertical_alignment = icon_style.vertical_alignment,
					size = { ACT_ARC_SEGMENT_LENGTH, ACT_ARC_SEGMENT_WIDTH },
					offset = { x + ACT_ARC_SHADOW_OFFSET, y + ACT_ARC_SHADOW_OFFSET, icon_style.offset[3] - 1 },
					pivot = { half_length, half_width },
					angle = angle,
					color = ACT_ARC_SHADOW_COLOR,
				},
			}
		end

		instance.widget_definitions.numeric_ui_act_arc =
			UIWidget.create_definition(passes, "toughness_bar", { visible = false })
	else
		instance.widget_definitions.numeric_ui_act_arc = nil
	end

	if mod.setting("team_whip_into_frenzy_stacks") then
		instance.widget_definitions.numeric_ui_whip_stacks = whip_stacks_definition()
	else
		instance.widget_definitions.numeric_ui_whip_stacks = nil
	end

	local pocketable_definition = instance.widget_definitions.pocketable
	local pocketable_style = pocketable_definition and pocketable_definition.style.texture

	if
		pocketable_style
		and mod.setting("highlight_improved_deployables")
		and mod.setting("improved_deployables_team_panels")
		and mod.setting("improved_deployables_annotation")
	then
		local icon_x, icon_y, icon_z = unpack(pocketable_style.offset)
		local x = icon_x + POCKETABLE_UPGRADE_ICON_X
		local y = icon_y + POCKETABLE_UPGRADE_ICON_Y
		local passes = {}

		-- every pass shows the same content.texture, the outline behind the icon
		for i = 1, #OUTLINE_OFFSETS do
			local outline_offset = OUTLINE_OFFSETS[i]

			passes[i] = {
				value_id = "texture",
				style_id = "outline_" .. i,
				pass_type = "texture",
				style = {
					horizontal_alignment = pocketable_style.horizontal_alignment,
					vertical_alignment = pocketable_style.vertical_alignment,
					size = { POCKETABLE_UPGRADE_ICON_SIZE, POCKETABLE_UPGRADE_ICON_SIZE },
					offset = { x + outline_offset[1], y + outline_offset[2], icon_z + 1 },
					color = POCKETABLE_UPGRADE_ICON_OUTLINE_COLOR,
				},
			}
		end

		passes[#passes + 1] = {
			value_id = "texture",
			style_id = "texture",
			pass_type = "texture",
			style = {
				horizontal_alignment = pocketable_style.horizontal_alignment,
				vertical_alignment = pocketable_style.vertical_alignment,
				size = { POCKETABLE_UPGRADE_ICON_SIZE, POCKETABLE_UPGRADE_ICON_SIZE },
				offset = { x, y, icon_z + 2 },
				-- the update gives it the pocketable icon's colour
				color = { 255, 255, 255, 255 },
			},
		}

		-- hidden until the update shows it: a texture pass without a value draws the engine's placeholder texture
		instance.widget_definitions.numeric_ui_pocketable_upgrade_icon =
			UIWidget.create_definition(passes, "toughness_bar", { visible = false })
	else
		instance.widget_definitions.numeric_ui_pocketable_upgrade_icon = nil
	end

	if mod.setting("health_text") then
		instance.widget_definitions.health_text = UIWidget.create_definition({
			{
				value_id = "text_3",
				style_id = "text_3",
				pass_type = "text",
				value = "0",
				style = table_merge_recursive(table_clone(health_text_style), {
					index = 3,
					text_color = UIHudSettings.color_tint_main_1,
					default_color = UIHudSettings.color_tint_main_1,
					dimmed_color = UIHudSettings.color_tint_main_3,
					offset = { 28 },
				}),
			},
			{
				value_id = "text_2",
				style_id = "text_2",
				pass_type = "text",
				value = "0",
				style = table_merge_recursive(table_clone(health_text_style), {
					index = 2,
					text_color = UIHudSettings.color_tint_main_1,
					default_color = UIHudSettings.color_tint_main_1,
					dimmed_color = UIHudSettings.color_tint_main_3,
					offset = { 20 },
				}),
			},
			{
				value_id = "text_1",
				style_id = "text_1",
				pass_type = "text",
				value = "0",
				style = table_merge_recursive(table_clone(health_text_style), {
					index = 1,
					text_color = UIHudSettings.color_tint_main_1,
					default_color = UIHudSettings.color_tint_main_1,
					dimmed_color = UIHudSettings.color_tint_main_3,
					offset = { 12 },
				}),
			},
		}, "bar")
	else
		instance.widget_definitions.health_text = nil
	end

	if mod.setting("golden_health_text") then
		-- Vanilla shows a teammate's golden health only by colouring the bar. Its own panel's widget is filled in for
		-- team panels too once they support the feature: it writes text_1 and plus_sign, and rewrites the offset of
		-- the text_1 style
		local golden_health_x = GOLDEN_HEALTH_TEXT_X
			+ coherency_indicator_x(instance.widget_definitions.coherency_indicator)
			- COHERENCY_INDICATOR_X

		instance.widget_definitions.golden_health_text = UIWidget.create_definition(
			{
				{
					value_id = "plus_sign",
					style_id = "plus_sign",
					pass_type = "text",
					value = "+",
					style = table_merge_recursive(table_clone(health_text_style), {
						text_color = UIHudSettings.color_tint_10,
						offset = { GOLDEN_HEALTH_PLUS_X },
					}),
				},
				{
					value_id = "text_1",
					style_id = "text_1",
					pass_type = "text",
					value = "0",
					style = table_merge_recursive(table_clone(health_text_style), {
						horizontal_alignment = "right",
						text_horizontal_alignment = "center",
						size = { GOLDEN_HEALTH_NUMBER_WIDTH, bar_size[2] },
						text_color = UIHudSettings.color_tint_10,
						offset = { 68 },
					}),
				},
			},
			"bar",
			{ visible = false },
			nil,
			nil,
			{ offset = { golden_health_x, 0, 0 } }
		)
	else
		instance.widget_definitions.golden_health_text = nil
	end

	if mod.setting("proportional_golden_health_bar") then
		instance.widget_definitions.numeric_ui_golden_health_bar = golden_health_bar_definition(instance)
	else
		instance.widget_definitions.numeric_ui_golden_health_bar = nil
	end

	if mod.setting("toughness_text") then
		instance.widget_definitions.toughness_text = UIWidget.create_definition({
			{
				value_id = "text_3",
				style_id = "text_3",
				pass_type = "text",
				value = "0",
				style = table_merge_recursive(table_clone(tough_text_style), {
					index = 3,
					text_color = UIHudSettings.color_tint_6,
					default_color = UIHudSettings.color_tint_6,
					dimmed_color = UIHudSettings.color_tint_7,
					offset = { 28 },
				}),
			},
			{
				value_id = "text_2",
				style_id = "text_2",
				pass_type = "text",
				value = "0",
				style = table_merge_recursive(table_clone(tough_text_style), {
					index = 2,
					text_color = UIHudSettings.color_tint_6,
					default_color = UIHudSettings.color_tint_6,
					dimmed_color = UIHudSettings.color_tint_7,
					offset = { 20 },
				}),
			},
			{
				value_id = "text_1",
				style_id = "text_1",
				pass_type = "text",
				value = "0",
				style = table_merge_recursive(table_clone(tough_text_style), {
					index = 1,
					text_color = UIHudSettings.color_tint_6,
					default_color = UIHudSettings.color_tint_6,
					dimmed_color = UIHudSettings.color_tint_7,
					offset = { 12 },
				}),
			},
		}, "toughness_bar")
	else
		instance.widget_definitions.toughness_text = nil
	end
end)

mod:hook_require(PERSONAL_HUD_DEF_PATH, function(instance)
	if mod.setting("proportional_golden_health_bar") then
		instance.widget_definitions.numeric_ui_golden_health_bar = golden_health_bar_definition(instance)
	else
		instance.widget_definitions.numeric_ui_golden_health_bar = nil
	end
end)

local function hide_numericui_ability_cd(ability_bar_widget, ability_text_widget, show_ability_text, show_ability_bar)
	if show_ability_text then
		ability_text_widget.dirty = ability_text_widget.visible
		ability_text_widget.visible = false
	end

	if show_ability_bar then
		ability_bar_widget.dirty = ability_bar_widget.visible
		ability_bar_widget.visible = false
	end
end

local function layout_numericui_ability_bar(ability_bar_widget, num_segments)
	local style = ability_bar_widget.style
	local segment_width = (bar_size[1] - (num_segments - 1) * ABILITY_BAR_SEGMENT_SPACING) / num_segments

	for i = 1, ABILITY_BAR_MAX_SEGMENTS do
		local segment_style = style[ability_bar_segment_ids[i]]
		local background_style = style[ability_bar_segment_background_ids[i]]
		local visible = i <= num_segments
		local x = (i - 1) * (segment_width + ABILITY_BAR_SEGMENT_SPACING)

		segment_style.visible = visible
		segment_style.offset[1] = x
		background_style.visible = visible
		background_style.offset[1] = x
		background_style.size[1] = segment_width
	end

	local content = ability_bar_widget.content

	content._numericui_num_segments = num_segments
	content._numericui_segment_width = segment_width
	ability_bar_widget.dirty = true
end

-- Puts the strip's segments where vanilla's _draw_health_bar puts the wound segments, on the bar's current width
local function layout_numericui_golden_health_bar(self, widget, num_segments)
	local style = widget.style
	local bar_width = self:scenegraph_size("bar")[1]
	local segment_width = (bar_width - (num_segments - 1) * GOLDEN_HEALTH_BAR_SEGMENT_SPACING) / num_segments

	for i = 1, GOLDEN_HEALTH_BAR_MAX_SEGMENTS do
		local segment_style = style[golden_health_bar_segment_ids[i]]

		segment_style.visible = i <= num_segments
		segment_style.offset[1] = (i - 1) * (segment_width + GOLDEN_HEALTH_BAR_SEGMENT_SPACING)
		segment_style.size[1] = 0
	end

	local content = widget.content

	content._numericui_num_segments = num_segments
	content._numericui_segment_width = segment_width
	content._numericui_fraction = nil
	widget.dirty = true
end

-- The share of their maximum golden health a teammate has left, filled across the wound segments the way vanilla fills
-- health. Hidden while dead or hogtied (vanilla draws no bar) or knocked down (vanilla's bar is red), and without
-- golden health, a health extension or a synced maximum
local function update_numericui_golden_health_bar(self, health_extension, widget, ui_renderer)
	local golden_health = health_extension and health_extension:golden_health() or 0
	local fraction = 0

	if golden_health > 0 and not (self._dead or self._show_as_dead or self._hogtied or self._knocked_down) then
		local max_golden_health = health_extension:max_golden_health()

		if max_golden_health and max_golden_health > 0 then
			fraction = math_clamp(golden_health / max_golden_health, 0, 1)
		end
	end

	local visible = fraction > 0
	local content = widget.content

	if visible then
		-- vanilla's wound count, which its segments are laid out with
		local num_segments = self._health_max_wounds or 1

		if num_segments < 1 or num_segments > GOLDEN_HEALTH_BAR_MAX_SEGMENTS then
			num_segments = 1
		end

		if content._numericui_num_segments ~= num_segments then
			layout_numericui_golden_health_bar(self, widget, num_segments)
		end

		if content._numericui_fraction ~= fraction then
			local style = widget.style
			local segment_width = content._numericui_segment_width
			local filled = fraction * num_segments

			content._numericui_fraction = fraction

			for i = 1, num_segments do
				local segment_fill = math_clamp(filled - (i - 1), 0, 1)
				-- whole units, so the retained strip only re-renders when it visibly changes
				local width = segment_fill >= 1 and segment_width or math_floor(segment_width * segment_fill + 0.5)

				if i == 1 and width < GOLDEN_HEALTH_BAR_MIN_WIDTH then
					width = GOLDEN_HEALTH_BAR_MIN_WIDTH
				end

				local size = style[golden_health_bar_segment_ids[i]].size

				if size[1] ~= width then
					size[1] = width
					widget.dirty = true
				end
			end
		end
	end

	if content.visible ~= visible then
		self:_set_widget_visible(widget, visible, ui_renderer)
	end
end

-- The "+N" golden health text takes the strip's colour. Vanilla sets the number's colour again whenever the amount
-- changes, so it's put back after vanilla's update, before the panel draws
local function update_numericui_golden_health_text_color(self, widget)
	local color = self._numericui_golden_health_color
	local number_style = widget.style.text_1
	local plus_style = self._numericui_golden_health_plus_style

	if number_style and number_style.text_color ~= color then
		number_style.text_color = color
		widget.dirty = true
	end

	if plus_style and plus_style.text_color ~= color then
		plus_style.text_color = color
		widget.dirty = true
	end
end

local function update_numericui_ability_bar(ability_bar_widget, max_charges, remaining_charges, charge_progress)
	-- more charges than segments collapse to a single bar that reads ready while any charge is left
	local num_segments = (max_charges >= 1 and max_charges <= ABILITY_BAR_MAX_SEGMENTS) and max_charges or 1
	local content = ability_bar_widget.content

	if content._numericui_num_segments ~= num_segments then
		layout_numericui_ability_bar(ability_bar_widget, num_segments)
	end

	local style = ability_bar_widget.style
	local segment_width = content._numericui_segment_width
	local charged_segments = math_min(remaining_charges, num_segments)

	for i = 1, num_segments do
		local segment_style = style[ability_bar_segment_ids[i]]
		local width = 0
		local color = ability_bar_cooldown_color

		if i <= charged_segments then
			width = segment_width
			color = UIHudSettings.color_tint_secondary_1
		elseif i == charged_segments + 1 then
			-- quantize to whole pixels so the retained bar only re-renders when it visibly grows
			width = math_floor(segment_width * charge_progress + 0.5)
		end

		local segment_size = segment_style.size

		if segment_size[1] ~= width or segment_style.color ~= color then
			segment_size[1] = width
			segment_style.color = color
			ability_bar_widget.dirty = true
		end
	end
end

-- Progress of the charge being regenerated. A teammate's copy of the ability extension prices a charge at the
-- template cost and ignores cost modifiers, while the synced max resource, resource and charge count include
-- them, so the cost per charge comes from the synced values. This equals vanilla's progress for local extensions.
local function ability_charge_regen_progress(ability_extension, regen_progress_func, max_charges, remaining_charges)
	local max_resource = ability_extension:max_ability_resource(ABILITY_TYPE)

	-- nothing synced yet
	if max_charges <= 0 or max_resource <= 0 then
		return math_clamp(regen_progress_func(ability_extension, ABILITY_TYPE) or 0, 0, 1)
	end

	local cost_per_charge = max_resource / max_charges
	local charge_resource = ability_extension:remaining_ability_resource(ABILITY_TYPE)
		- remaining_charges * cost_per_charge

	return math_clamp(charge_resource / cost_per_charge, 0, 1)
end

-- A Sister Novitiate's Faith as one bar, whatever her Acts cost: Faith is a pool every Act and several talents spend, not
-- charges or a cooldown
local function update_numericui_faith_bar(ability_bar_widget, faith_fraction)
	local content = ability_bar_widget.content

	if content._numericui_num_segments ~= 1 then
		layout_numericui_ability_bar(ability_bar_widget, 1)
	end

	local segment_style = ability_bar_widget.style[ability_bar_segment_ids[1]]
	local segment_size = segment_style.size
	-- quantize to whole pixels so the retained bar only re-renders when it visibly changes
	local width = math_floor(content._numericui_segment_width * faith_fraction + 0.5)

	if segment_size[1] ~= width or segment_style.color ~= FAITH_BAR_COLOR then
		segment_size[1] = width
		segment_style.color = FAITH_BAR_COLOR
		ability_bar_widget.dirty = true
	end
end

-- The bar shows a Sister Novitiate's Faith as a share of her max. The number shows her whole Faith, as her own HUD's
-- Faith gauge does, which talents can raise to 200 and a Mortis Trials boon to 300, or with faith_as_absolute off that
-- share in percent. Either fits the cooldown number's three-digit format. Both show at every level, empty included.
-- A teammate's Faith is nil until their unit's synced data has arrived, and their max 0 until it has synced. The server
-- syncs Faith every frame but the max only twice a second, so Faith briefly runs past an increased max
local function update_numericui_faith(
	ability_extension,
	unit_data_extension,
	ability_bar_widget,
	ability_text_widget,
	show_ability_text,
	show_ability_bar
)
	local faith_component = unit_data_extension and unit_data_extension:read_component(ABILITY_TYPE)
	local max_faith = faith_component and faith_component.resource and ability_extension:max_ability_resource(ABILITY_TYPE)

	if not max_faith or max_faith <= 0 then
		hide_numericui_ability_cd(ability_bar_widget, ability_text_widget, show_ability_text, show_ability_bar)

		return
	end

	local faith = ability_extension:remaining_ability_resource(ABILITY_TYPE)
	local faith_fraction = math_clamp(faith / max_faith, 0, 1)

	if show_ability_text then
		local content = ability_text_widget.content
		local text_style = ability_text_widget.style.text
		local value

		if mod.setting("faith_as_absolute") then
			value = math_floor(math_clamp(faith, 0, max_faith))
		else
			-- from the raw values, so whole Faith divides exactly: 57 / 100 * 100 would floor to 56
			value = math_floor(math_clamp(faith * 100 / max_faith, 0, 100))
		end

		if not ability_text_widget.visible then
			ability_text_widget.visible = true
			ability_text_widget.dirty = true
		end

		if text_style.text_color ~= text_style.default_color then
			text_style.text_color = text_style.default_color
			ability_text_widget.dirty = true
		end

		if content._numericui_last_value ~= value then
			content._numericui_last_value = value
			content.text = string_format("%03d", value)
			ability_text_widget.dirty = true
		end
	end

	if show_ability_bar then
		if not ability_bar_widget.visible then
			ability_bar_widget.visible = true
			ability_bar_widget.dirty = true
		end

		update_numericui_faith_bar(ability_bar_widget, faith_fraction)
	end
end

local function update_numericui_ability_cd(
	self,
	ability_extension,
	unit_data_extension,
	ability_bar_widget,
	ability_text_widget
)
	local hide_widgets = (self._show_as_dead or self._dead or self._hogtied)
	local show_ability_text = (mod.setting("ability_cd_text") and ability_text_widget)
	local show_ability_bar = (mod.setting("ability_cd_bar") and ability_bar_widget)

	-- the personal panel has no cooldown widgets, so there is nothing to update
	if not show_ability_text and not show_ability_bar then
		return
	end

	-- a dead teammate has no unit, so no ability extension either
	if hide_widgets or not ability_extension then
		hide_numericui_ability_cd(ability_bar_widget, ability_text_widget, show_ability_text, show_ability_bar)

		return
	end

	if self._numericui_is_sister then
		update_numericui_faith(
			ability_extension,
			unit_data_extension,
			ability_bar_widget,
			ability_text_widget,
			show_ability_text,
			show_ability_bar
		)

		return
	end

	-- Darktide 1.13.0 regenerates abilities as a resource instead of counting down a cooldown
	local regen_progress_func = ability_extension.get_ability_resource_regen_progress
	local max_regen_time_func = ability_extension.max_regen_time_for_ability_charge

	if not regen_progress_func or not max_regen_time_func then
		hide_numericui_ability_cd(ability_bar_widget, ability_text_widget, show_ability_text, show_ability_bar)

		return
	end

	local remaining_charges = ability_extension:remaining_ability_charges(ABILITY_TYPE)
	local max_charges = ability_extension:max_ability_charges(ABILITY_TYPE)
	local is_regenerating = remaining_charges < max_charges
	-- progress of the charge being regenerated, which only exists while a charge is missing
	local regen_progress = 1

	if is_regenerating then
		regen_progress =
			ability_charge_regen_progress(ability_extension, regen_progress_func, max_charges, remaining_charges)
	end

	if show_ability_text then
		-- counts down to the next charge, even while the teammate still has one available
		if not is_regenerating then
			if ability_text_widget.visible then
				ability_text_widget.visible = false
				ability_text_widget.content._numericui_last_value = nil
				ability_text_widget.dirty = true
			end
		else
			local content = ability_text_widget.content
			-- the base-rate charge time is the only regen timing synced for teammates, so under regen
			-- buffs this counts down faster than the clock, but it always reaches zero as the bar fills
			local time_remaining = (1 - regen_progress) * (max_regen_time_func(ability_extension, ABILITY_TYPE) or 0)
			local display_value = math_floor(time_remaining)
			local text_style = ability_text_widget.style.text
			-- dimmed while the teammate still has a charge available, full brightness once they have none
			local text_color = remaining_charges > 0 and text_style.dimmed_color or text_style.default_color

			if not ability_text_widget.visible then
				ability_text_widget.visible = true
				ability_text_widget.dirty = true
			end

			if text_style.text_color ~= text_color then
				text_style.text_color = text_color
				ability_text_widget.dirty = true
			end

			-- only re-render the text when the displayed value changes
			if content._numericui_last_value ~= display_value then
				content._numericui_last_value = display_value

				local text = string_format("%03d", time_remaining)

				if content.text ~= text then
					content.text = text
					ability_text_widget.dirty = true
				end
			end
		end
	end

	if show_ability_bar then
		-- matches vanilla's ability HUD, which shows paused regen as an empty bar
		local charge_progress = regen_progress

		if is_regenerating and ability_extension:is_ability_resource_regen_paused(ABILITY_TYPE) then
			charge_progress = 0
		end

		if not ability_bar_widget.visible then
			ability_bar_widget.visible = true
			ability_bar_widget.dirty = true
		end

		update_numericui_ability_bar(ability_bar_widget, max_charges, remaining_charges, charge_progress)
	end
end

mod:hook_safe("HudElementPlayerPanelBase", "destroy", function(self)
	if mod.setting("ability_cd_text") then
		local ability_text_widget = self._widgets_by_name.ability_text

		if ability_text_widget then
			ability_text_widget.visible = false
			ability_text_widget.dirty = true
		end
	end

	if mod.setting("ability_cd_bar") then
		local ability_bar_widget = self._widgets_by_name.ability_bar

		if ability_bar_widget then
			ability_bar_widget.visible = false
			ability_bar_widget.dirty = true
		end
	end
end)

local function update_numericui_peril(self, unit_data_extension, peril_icon_widget, total_max_ammo)
	local warp_charge_component = unit_data_extension:read_component("warp_charge")
	local warp_charge_level = warp_charge_component.current_percentage
	local peril_style = peril_icon_widget.style
	local show_icon = mod.setting("peril_icon")
	local peril_color = nil

	if warp_charge_level > 0.98 then
		peril_color = peril_color_critical
	elseif warp_charge_level > 0.75 then
		peril_color = peril_color_high
	elseif warp_charge_level > 0.5 then
		peril_color = peril_color_moderate
	else
		peril_color = peril_color_low
	end

	if show_icon and peril_color ~= peril_style.icon_text.text_color then
		peril_style.icon_text.text_color = peril_color
		peril_style.icon_text_stacked.text_color = peril_color
		peril_icon_widget.dirty = true
	end

	if not mod.setting("peril_text") then
		return
	end

	local peril_content = peril_icon_widget.content
	local unavailable = self._show_as_dead or self._dead or self._hogtied
	local peril_percent = not unavailable and math_round(warp_charge_level * 100) or nil
	-- with no ammo text to show, the percent takes the ammo text's slot and the skull keeps its full size
	local in_ammo_slot = total_max_ammo == 0 or not mod.setting("ammo_text")

	-- only re-render the retained widget when the displayed percent or its place changes
	if
		peril_content._numericui_peril_percent ~= peril_percent
		or peril_content._numericui_peril_in_ammo_slot ~= in_ammo_slot
	then
		local text = peril_percent and string_format("%1d%%", peril_percent) or ""

		peril_content._numericui_peril_percent = peril_percent
		peril_content._numericui_peril_in_ammo_slot = in_ammo_slot
		peril_content.peril_ammo_slot_text = in_ammo_slot and text or ""
		-- without the skull, the ammo text carries the percent after a gun's ammo count instead
		peril_content.peril_text = (in_ammo_slot or not show_icon) and "" or text

		if show_icon then
			-- next to a gun's ammo text, the skull shrinks to stack under the percent
			peril_content.icon_text = in_ammo_slot and PERIL_ICON or ""
			peril_content.icon_text_stacked = in_ammo_slot and "" or PERIL_ICON
		end

		peril_icon_widget.dirty = true
	end

	-- checked on its own, as it steps on the unrounded peril and can change within one displayed percent
	if peril_color ~= peril_style.peril_text.text_color then
		peril_style.peril_text.text_color = peril_color
		peril_style.peril_ammo_slot_text.text_color = peril_color
		peril_icon_widget.dirty = true
	end

	if not in_ammo_slot and not show_icon then
		return peril_percent, peril_color
	end
end

local function update_numericui_ammo(self, unit_data_extension, ammo_text_widget, peril_icon_widget)
	local weapon_slots = self._weapon_slots
	local total_current_ammo = 0
	local total_max_ammo = 0

	for i = 1, #weapon_slots do
		local slot_id = weapon_slots[i]
		local inventory_component = unit_data_extension:read_component(slot_id)

		if inventory_component then
			local max_clip = Ammo.max_ammo_in_clips(inventory_component) or 0
			local max_reserve = Ammo.max_ammo_in_reserve(inventory_component) or 0
			local current_clip = Ammo.current_ammo_in_clips(inventory_component) or 0
			local current_reserve = Ammo.current_ammo_in_reserve(inventory_component) or 0
			total_current_ammo = total_current_ammo + current_clip + current_reserve
			total_max_ammo = total_max_ammo + max_clip + max_reserve
		end
	end

	-- the ammo totals also decide where the peril percent goes. It comes back when it follows the ammo count
	local peril_percent = nil
	local peril_color = nil

	if peril_icon_widget and peril_icon_widget.visible then
		peril_percent, peril_color = update_numericui_peril(self, unit_data_extension, peril_icon_widget, total_max_ammo)
	end

	if not ammo_text_widget then
		return
	end

	local show_as_empty = total_max_ammo == 0 or self._show_as_dead or self._dead or self._hogtied

	-- only re-render the retained widget when the displayed values change
	if
		total_current_ammo ~= self._numericui_ammo_current
		or total_max_ammo ~= self._numericui_ammo_max
		or show_as_empty ~= self._numericui_ammo_empty
		or peril_percent ~= self._numericui_ammo_peril_percent
		or peril_color ~= self._numericui_ammo_peril_color
	then
		self._numericui_ammo_current = total_current_ammo
		self._numericui_ammo_max = total_max_ammo
		self._numericui_ammo_empty = show_as_empty
		self._numericui_ammo_peril_percent = peril_percent
		self._numericui_ammo_peril_color = peril_color

		if show_as_empty then
			-- No ammo or dead
			ammo_text_widget.content.text = ""
		else
			-- Ammo
			local text = nil

			if mod.setting("ammo_as_percent") then
				text = string_format("%1d%%", (total_current_ammo / total_max_ammo) * 100)
			else
				text = string_format("%1d/%1d", total_current_ammo, total_max_ammo)
			end

			-- the peril percent follows in its own colour, on the same line and in the same font
			if peril_percent then
				text = string_format(
					"%s {#color(%d,%d,%d)}%1d%%{#reset()}",
					text,
					peril_color[2],
					peril_color[3],
					peril_color[4],
					peril_percent
				)
			end

			ammo_text_widget.content.text = text
			ammo_text_widget.style.text.text_color = self._widgets_by_name.ammo_status.style.ammo.color
		end
		ammo_text_widget.dirty = true
	end
end

-- an item's material fields that ItemPackage loads as packages named after their value
local ITEM_PACKAGE_MATERIAL_FIELDS = { "hud_icon", "icon", "icon_material", "material_resource" }

local function item_loads_material(item, material)
	for i = 1, #ITEM_PACKAGE_MATERIAL_FIELDS do
		if item[ITEM_PACKAGE_MATERIAL_FIELDS[i]] == material then
			return true
		end
	end

	return false
end

-- The weapon HUD's Blitz icon, and whether it has to be held. Mostly it's an item's hud_icon, which loads with the
-- teammate's loadout. Zealot knives, the Hive Scum flash grenade and the Skitarius force field put no item in the Blitz
-- slot, but their ability names one, which loads the same way. When that item doesn't carry the ability's icon (force
-- field), and for the Arbites whistle, which has no item at all, the icon can only come with the HUD's own packages,
-- which stay loaded as long as the HUD
local function blitz_hud_icon(extensions)
	local visual_loadout_extension = extensions.visual_loadout
	local item = visual_loadout_extension and visual_loadout_extension:item_from_slot(GRENADE_SLOT_NAME)
	local item_icon = item and item.hud_icon

	if item then
		if item_icon and item_icon ~= "" then
			return item_icon, true
		end

		return nil, false
	end

	local ability_extension = extensions.ability
	local ability = ability_extension and ability_extension:equipped_abilities()[GRENADE_ABILITY_TYPE]

	-- an item Blitz whose item hasn't synced yet only has a placeholder icon on its ability
	if not ability or ability.inventory_item_name then
		return nil, false
	end

	local icon = ability.hud_icon ~= "" and ability.hud_icon or nil
	local item_reference = ability.inventory_item_reference
	local referenced_item = item_reference
		and MasterItems.item_exists(item_reference)
		and MasterItems.get_item(item_reference)

	if referenced_item then
		local referenced_icon = referenced_item.hud_icon

		if referenced_icon and referenced_icon ~= "" then
			return referenced_icon, true
		end

		if icon and item_loads_material(referenced_item, icon) then
			return icon, true
		end
	end

	if icon and Application.can_get_resource("material", icon) then
		return icon, false
	end

	return nil, false
end

-- Package references on the item icons the team panels show, per HUD: hud -> icon -> load id. PackageSynchronizer
-- unloads a teammate's icons 3 seconds after they leave or a player takes over their bot, and the game crashes if the
-- HUD's renderer still references one then. Letting go when the panel was destroyed wasn't enough, the renderer could
-- still hold the icon. So an icon stays held until its HUD has destroyed its renderer
local held_blitz_icons = {}

local function hold_blitz_icon(hud, icon)
	local icons = held_blitz_icons[hud]

	if not icons then
		icons = {}
		held_blitz_icons[hud] = icons
	end

	local load_id = icons[icon]

	if not load_id then
		load_id = Managers.package:load(icon, BLITZ_ICON_PACKAGE_REFERENCE)
		icons[icon] = load_id
	end

	return load_id
end

-- runs after the HUD destroyed its elements and its renderer, so nothing can draw the icons any more
mod:hook_safe("UIHud", "destroy", function(self)
	mod.release_upgrade_icon(self)

	-- PlayerWeapon.lua's pickup Stimm icons, held the same way
	if mod.release_pickup_stimm_icons then
		mod.release_pickup_stimm_icons(self)
	end

	local icons = held_blitz_icons[self]

	if not icons then
		return
	end

	held_blitz_icons[self] = nil

	for _, load_id in pairs(icons) do
		Managers.package:release(load_id)
	end
end)

-- Whether the panel's player is a Sister Novitiate, read again only when their profile changes, which gives a new table
local function update_numericui_sister(self, player)
	local profile = player:profile()

	if profile == self._numericui_profile then
		return
	end

	local archetype = profile and profile.archetype
	local is_sister = archetype ~= nil and archetype.name == SISTER_ARCHETYPE_NAME

	self._numericui_profile = profile

	if is_sister ~= (self._numericui_is_sister or false) then
		self._numericui_is_sister = is_sister
		-- vanilla presents its Blitz icon again only on a change, which puts it back when the arc goes
		self._grenade_ability_status = nil
	end
end

-- The arc takes the place of vanilla's Blitz icon, which shows a Sister's Blitz slot Act with a generic icon, or none.
-- Vanilla shows its icon again whenever it presents it, so it's hidden again before the panel draws, and before
-- NumericUI's outline follows it. The arc shows where vanilla shows that icon: while the teammate is alive and not
-- hogtied. A slot reads nil while its Act isn't known yet, as for a moment after a teammate's unit spawns, and then the
-- arc stays hidden rather than showing a slot as empty. An Act missing from ACT_NUMBERS, as from a later game update,
-- lights no segment
local function update_numericui_act_arc(self, ability_extension, widget, ui_renderer)
	local combat_ability, grenade_ability = nil, nil

	if self._numericui_is_sister then
		local icon_widget = self._widgets_by_name.throwable

		if icon_widget.content.visible ~= false then
			self:_set_widget_visible(icon_widget, false, ui_renderer)
		end

		if ability_extension and not self._dead and not self._hogtied then
			combat_ability = ability_extension:ability_is_equipped(ABILITY_TYPE)
			grenade_ability = ability_extension:ability_is_equipped(GRENADE_ABILITY_TYPE)
		end
	end

	local visible = combat_ability ~= nil and grenade_ability ~= nil
	local content = widget.content

	if
		visible
		and (
			content._numericui_combat_ability ~= combat_ability
			or content._numericui_grenade_ability ~= grenade_ability
		)
	then
		-- the empty slots' placeholder ability has no number
		local combat_act = ACT_NUMBERS[combat_ability.name]
		local grenade_act = ACT_NUMBERS[grenade_ability.name]
		local style = widget.style

		content._numericui_combat_ability = combat_ability
		content._numericui_grenade_ability = grenade_ability

		for i = 1, NUM_ACTS do
			style[act_arc_style_ids[i]].color = i == combat_act and ACT_ARC_ABILITY_COLOR
				or i == grenade_act and ACT_ARC_BLITZ_COLOR
				or ACT_ARC_EMPTY_COLOR
		end

		widget.dirty = true
	end

	if content.visible ~= visible then
		self:_set_widget_visible(widget, visible, ui_renderer)
	end
end

-- vanilla only sets its icon here, when the Blitz's charge status, visibility or small icon changes
mod:hook(
	"HudElementTeamPlayerPanel",
	"_update_grenade_ability_presentation",
	function(func, self, status, visible, hud_icon, ui_renderer)
		local detailed_icon = nil
		local pending_icon, pending_load_id = nil, nil

		if mod.setting("blitz_hud_icon") then
			local extensions = self:_player_extensions(self._data.player)
			local icon, held = nil, false

			if extensions then
				icon, held = blitz_hud_icon(extensions)
			end

			if held then
				local load_id = hold_blitz_icon(self._parent, icon)

				if Managers.package:has_loaded_id(load_id) then
					detailed_icon = icon
				else
					pending_icon, pending_load_id = icon, load_id
				end
			else
				detailed_icon = icon
			end

			hud_icon = detailed_icon or hud_icon
		end

		func(self, status, visible, hud_icon, ui_renderer)

		self._numericui_blitz_detailed_icon = detailed_icon
		-- vanilla only sets its icon again on a change, so the outline update puts this one in once it has loaded
		self._numericui_blitz_pending_icon = pending_icon
		self._numericui_blitz_pending_load_id = pending_load_id
	end
)

-- Grows vanilla's icon to the detailed size around its centre, or puts it back. Every panel's style is its own copy
local function resize_numericui_blitz_icon(self, icon_widget, detailed)
	local style = icon_widget.style.texture
	local offset = style.offset
	local size = style.size
	local base = self._numericui_blitz_icon_base

	if not base then
		base = { offset[1], offset[2], size[1], size[2] }
		self._numericui_blitz_icon_base = base
	end

	local grow_x = detailed and (BLITZ_ICON_DETAILED_SIZE - base[3]) / 2 or 0
	local grow_y = detailed and (BLITZ_ICON_DETAILED_SIZE - base[4]) / 2 or 0

	offset[1] = base[1] - grow_x
	offset[2] = base[2] - grow_y
	size[1] = base[3] + grow_x * 2
	size[2] = base[4] + grow_y * 2
	icon_widget.dirty = true
	self._numericui_blitz_icon_enlarged = detailed
end

-- Puts in a detailed icon that was still loading, sizes the icon for what it shows, and keeps the outline on it. The
-- outline only shows while the icon shows a detailed one
local function update_numericui_blitz_icon_outline(self, widget, ui_renderer)
	local icon_widget = self._widgets_by_name.throwable
	local icon_content = icon_widget.content
	local pending_icon = self._numericui_blitz_pending_icon

	if pending_icon and Managers.package:has_loaded_id(self._numericui_blitz_pending_load_id) then
		self._numericui_blitz_pending_icon = nil
		self._numericui_blitz_pending_load_id = nil
		self._numericui_blitz_detailed_icon = pending_icon
		icon_content.texture = pending_icon
		icon_widget.dirty = true
	end

	local texture = icon_content.texture
	local detailed = texture == self._numericui_blitz_detailed_icon

	if self._numericui_blitz_icon_enlarged ~= detailed then
		resize_numericui_blitz_icon(self, icon_widget, detailed)
	end

	local visible = detailed and icon_content.visible ~= false
	local content = widget.content

	if visible and content.texture ~= texture then
		content.texture = texture
		widget.dirty = true
	end

	if content.visible ~= visible then
		self:_set_widget_visible(widget, visible, ui_renderer)
	end

	if not visible and content.texture ~= THROWABLE_DEFAULT_ICON then
		content.texture = THROWABLE_DEFAULT_ICON
	end
end

-- The count belongs to vanilla's Blitz icon, so it shows and hides with the icon and takes its colour. Bots and
-- Blitzes without charges, like Smite, get no count, since vanilla doesn't track their charges either
local function update_numericui_blitz_charges(self, player, ability_extension, widget, ui_renderer)
	local count = nil

	if
		self._grenade_ability_visible
		and ability_extension
		and player:is_human_controlled()
		and ability_extension:ability_is_equipped(GRENADE_ABILITY_TYPE)
		and ability_extension:max_ability_charges(GRENADE_ABILITY_TYPE) > 0
	then
		count = ability_extension:remaining_ability_charges(GRENADE_ABILITY_TYPE)
	end

	local visible = count ~= nil
	local content = widget.content

	if content.visible ~= visible then
		self:_set_widget_visible(widget, visible, ui_renderer)
	end

	if not visible then
		return
	end

	local status = self._grenade_ability_status

	-- only re-render the retained widget when the count or the icon's colour changes
	if content._numericui_count ~= count or content._numericui_status ~= status then
		content._numericui_count = count
		content._numericui_status = status
		content.text = string_format("%d", count)
		-- vanilla recolours the icon's colour table in place, so the text shares it
		widget.style.text.text_color = self._widgets_by_name.throwable.style.texture.color
		widget.dirty = true
	end
end

-- The peril widget's visible flag marks a Psyker. The archetype comes from the player's profile, which a bot replacing
-- a leaving player already has while its unit hasn't spawned yet. Until the profile has synced, the widget stays
-- hidden. Returns whether the archetype was known
local function mark_numericui_peril_owner(self, player)
	local peril_icon_widget = self._widgets_by_name.numeric_ui_peril_icon

	if not peril_icon_widget then
		return true
	end

	-- guarded like vanilla's name prefix: player:archetype_name() would index a profile without an archetype
	local profile = player:profile()
	local archetype = profile and profile.archetype
	local archetype_name = archetype and archetype.name

	peril_icon_widget.visible = archetype_name == "psyker"
	peril_icon_widget.content.icon_text = mod.setting("peril_icon") and PERIL_ICON or ""

	return archetype_name ~= nil
end

-- Marks a teammate's Ammo or Medical Crate while placing it would give its improved effect, as the weapon HUD marks
-- your own: colours vanilla's pocketable icon and shows the upgrade icon on it, in the icon's colour. Both follow
-- vanilla's icon, which only shows while the teammate is alive, not hogtied, and carries something in the slot.
-- Vanilla never colours that icon after creating the panel, so its colour from before the first tint is the one to go
-- back to
local function update_numericui_improved_pocketable(self, extensions, upgrade_widget, t, ui_renderer)
	local pocketable_widget = self._widgets_by_name.pocketable
	local pocketable_style = pocketable_widget and pocketable_widget.style.texture

	if not pocketable_style then
		return
	end

	local pocketable_content = pocketable_widget.content
	local keyword = nil
	local improved = false

	if pocketable_content.visible ~= false and pocketable_content.texture then
		local visual_loadout_extension = extensions and extensions.visual_loadout
		local weapon_template = visual_loadout_extension
			and visual_loadout_extension:weapon_template_from_slot(POCKETABLE_SLOT_NAME)

		keyword = mod.improved_deployable_keyword(POCKETABLE_SLOT_NAME, weapon_template)
		improved = keyword and mod.is_deployable_improved(keyword, t) or false
	end

	if self._numericui_tint_improved_pocketable then
		local color = pocketable_style.color
		local base_color = self._numericui_pocketable_base_color
		local tint = improved and mod.improved_deployable_tint(keyword)

		if tint then
			if not base_color then
				self._numericui_pocketable_base_color = { color[1], color[2], color[3], color[4] }
			end

			-- only the RGB, like the weapon HUD
			if set_color_channels(color, tint, 2) then
				pocketable_widget.dirty = true
			end
		elseif base_color and set_color_channels(color, base_color, 2) then
			pocketable_widget.dirty = true
		end
	end

	if not upgrade_widget then
		return
	end

	local upgrade_icon = nil

	if improved then
		upgrade_icon = mod.upgrade_icon(self._parent)
	end

	local visible = upgrade_icon ~= nil
	local content = upgrade_widget.content

	if visible and content.texture ~= upgrade_icon then
		content.texture = upgrade_icon
		upgrade_widget.dirty = true
	end

	if visible and set_color_channels(upgrade_widget.style.texture.color, pocketable_style.color, 1) then
		upgrade_widget.dirty = true
	end

	if content.visible ~= visible then
		self:_set_widget_visible(upgrade_widget, visible, ui_renderer)
	end
end

-- Shows a teammate's Whip Into Frenzy stacks, or hides them while there are none or the teammate is dead: the buff ends
-- with their unit. The tracker hands out the same few strings, so a change is a plain comparison. The icon runs down
-- the current stack's time the way vanilla's buff bar does, through its material's progress, and stays full while the
-- stacks are unknown
local function update_numericui_whip_stacks(self, extensions, widget, ui_renderer)
	local text, progress = nil, nil

	if extensions and not self._show_as_dead then
		text, progress = mod.whip_stacks_text(extensions.unit, extensions.buff)
	end

	local visible = text ~= nil
	local content = widget.content

	if visible then
		local icon_style = widget.style.icon
		local dirty = false

		if content.text ~= text then
			content.text = text
			dirty = true
		end

		if icon_style then
			local material_values = icon_style.material_values
			local stepped = progress
					and math_ceil(progress * WHIP_STACKS_PROGRESS_STEPS) / WHIP_STACKS_PROGRESS_STEPS
				or 1

			if material_values.progress ~= stepped then
				material_values.progress = stepped
				dirty = true
			end
		end

		if dirty then
			widget.dirty = true
		end
	end

	if content.visible ~= visible then
		self:_set_widget_visible(widget, visible, ui_renderer)
	end
end

local function update_numericui_player_features(func, self, dt, t, player, ui_renderer)
	local widgets_by_name = self._widgets_by_name
	-- only team panels have the Act arc and the ability cooldown widgets, which show a Sister's Faith in place of a
	-- cooldown, and each of them can be turned off on its own
	local act_arc_widget = widgets_by_name.numeric_ui_act_arc
	local ability_bar_widget = widgets_by_name.ability_bar
	local ability_text_widget = widgets_by_name.ability_text

	if act_arc_widget or ability_bar_widget or ability_text_widget then
		update_numericui_sister(self, player)
	end

	func(self, dt, t, player, ui_renderer)

	if not self._numericui_peril_owner_known then
		self._numericui_peril_owner_known = mark_numericui_peril_owner(self, player)
	end

	local ammo_text_widget = widgets_by_name.numeric_ui_ammo_text
	local peril_icon_widget = widgets_by_name.numeric_ui_peril_icon
	local extensions = self:_player_extensions(player)
	local unit_data_extension = extensions and extensions.unit_data

	if (ammo_text_widget or peril_icon_widget) and unit_data_extension then
		local elapsed = (self._numericui_ammo_t or AMMO_UPDATE_INTERVAL) + dt

		if elapsed >= AMMO_UPDATE_INTERVAL then
			self._numericui_ammo_t = 0
			update_numericui_ammo(self, unit_data_extension, ammo_text_widget, peril_icon_widget)
		else
			self._numericui_ammo_t = elapsed
		end
	end

	local ability_extension = extensions and extensions.ability

	-- runs without a unit too, so the cooldown widgets hide for a dead teammate
	if mod.setting("ability_cd_text") or mod.setting("ability_cd_bar") then
		update_numericui_ability_cd(
			self,
			ability_extension,
			unit_data_extension,
			ability_bar_widget,
			ability_text_widget
		)
	end

	if act_arc_widget then
		update_numericui_act_arc(self, ability_extension, act_arc_widget, ui_renderer)
	end

	-- only team panels have it
	local whip_stacks_widget = widgets_by_name.numeric_ui_whip_stacks

	if whip_stacks_widget then
		update_numericui_whip_stacks(self, extensions, whip_stacks_widget, ui_renderer)
	end

	local blitz_icon_outline_widget = widgets_by_name.numeric_ui_blitz_icon_outline

	if blitz_icon_outline_widget then
		update_numericui_blitz_icon_outline(self, blitz_icon_outline_widget, ui_renderer)
	end

	local blitz_charges_widget = widgets_by_name.numeric_ui_blitz_charges

	if blitz_charges_widget then
		update_numericui_blitz_charges(self, player, ability_extension, blitz_charges_widget, ui_renderer)
	end

	local pocketable_upgrade_widget = widgets_by_name.numeric_ui_pocketable_upgrade_icon

	if pocketable_upgrade_widget or self._numericui_tint_improved_pocketable then
		update_numericui_improved_pocketable(self, extensions, pocketable_upgrade_widget, t, ui_renderer)
	end

	-- only panels created with proportional_golden_health_bar on have the strip, and only those that also took over the
	-- health bar's colour show it
	local golden_health_bar_widget = widgets_by_name.numeric_ui_golden_health_bar

	if golden_health_bar_widget and self._numericui_golden_health_bar then
		update_numericui_golden_health_bar(self, extensions and extensions.health, golden_health_bar_widget, ui_renderer)

		local golden_health_text_widget = widgets_by_name.golden_health_text

		if golden_health_text_widget then
			update_numericui_golden_health_text_color(self, golden_health_text_widget)
		end
	end
end

mod:hook("HudElementPersonalPlayerPanel", "_update_player_features", update_numericui_player_features)
mod:hook("HudElementTeamPlayerPanel", "_update_player_features", update_numericui_player_features)

-- vanilla hides its own toughness bars here for a dead or hogtied player. Its content.visible switch leaves
-- widget.visible alone, which marks a Psyker on the peril widget
mod:hook_safe("HudElementTeamPlayerPanel", "_set_dead", function(self, _is_dead, show_as_dead, ui_renderer)
	local widgets_by_name = self._widgets_by_name
	local visible = not show_as_dead

	for i = 1, #COMBAT_WIDGET_NAMES do
		local widget = widgets_by_name[COMBAT_WIDGET_NAMES[i]]

		if widget then
			self:_set_widget_visible(widget, visible, ui_renderer)
		end
	end

	-- the ammo text refreshes on the frame the player comes back instead of up to an interval later
	self._numericui_ammo_t = nil
end)

mod:hook("HudElementTeamPlayerPanel", "init", function(func, self, _parent, _draw_layer, _start_scale, data)
	HudElementTeamPlayerPanelSettings.feature_list.health_text = mod.setting("health_text")
	HudElementTeamPlayerPanelSettings.feature_list.golden_health_text = mod.setting("golden_health_text")
	HudElementTeamPlayerPanelSettings.feature_list.toughness_text = mod.setting("toughness_text")
	HudElementTeamPlayerPanelSettings.feature_list.level = mod.setting("level")

	take_over_golden_health_fill(self)

	func(self, _parent, _draw_layer, _start_scale, data)

	set_up_golden_health_bar(self)

	-- every panel's style is its own copy, so the shift can't add up. Bots get it too, keeping all rows aligned
	if mod.setting("blitz_charges_text") then
		local ammo_offset = self._widgets_by_name.ammo_status.style.ammo.offset

		ammo_offset[1] = ammo_offset[1] + BLITZ_CHARGES_AMMO_ICON_SHIFT
	end

	self._numericui_peril_owner_known = mark_numericui_peril_owner(self, data.player)

	local whip_stacks_widget = self._widgets_by_name.numeric_ui_whip_stacks

	if whip_stacks_widget then
		set_up_whip_stacks_icon(whip_stacks_widget)
	end

	-- the upgrade icon has its own widget only while it's on, but the tint needs a flag. A settings change recreates
	-- the HUD, so the panel keeps the settings it was created with
	self._numericui_tint_improved_pocketable = mod.setting("highlight_improved_deployables")
			and mod.setting("improved_deployables_team_panels")
			and mod.setting("improved_deployables_recolor")
		or false
end)

mod:hook("HudElementPersonalPlayerPanel", "init", function(func, self, parent, draw_layer, start_scale, data)
	take_over_golden_health_fill(self)

	func(self, parent, draw_layer, start_scale, data)

	set_up_golden_health_bar(self)
end)
