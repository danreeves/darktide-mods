-- Stand-ins for the game modules the mod requires, keyed by require path. Each entry is a
-- function that builds a fresh value for one environment. They hold only what the mod reads;
-- a test that needs more passes its own value through Env.new({ modules = { ... } }).

local function recorder(env, kind)
	return function(...)
		env.calls[#env.calls + 1] = { kind = kind, args = { ... } }
	end
end

-- A table that answers every key with a fresh default value, for settings tables such as
-- UIFontSettings whose entries are only copied by the mod.
local function defaults(make)
	return setmetatable({}, {
		__index = function(self, key)
			local value = make(key)

			rawset(self, key, value)

			return value
		end,
	})
end

return {
	["scripts/settings/breed/breeds"] = function(env)
		return dofile(env.root .. "tests/Healthbars/fixtures/breeds.lua")
	end,

	["scripts/settings/breed/breed_actions"] = function()
		return {}
	end,

	["scripts/settings/buff/buff_settings"] = function(env)
		return dofile(env.root .. "tests/Healthbars/fixtures/buff_settings.lua")(env)
	end,

	-- BuffTemplates: the templates of the fixture (a plain table, as the game's settings() returns).
	["scripts/settings/buff/buff_templates"] = function(env)
		return dofile(env.root .. "tests/Healthbars/fixtures/buff_templates.lua").templates
	end,

	-- DamageProfileTemplates: the profiles of the hits that renew a timed source (HealthbarsRenewals.lua),
	-- the burn's tick, melee ones, arcs, a push and an explosion without rules, each with its name
	-- (damage_profile_templates.lua:85-87) and the flags the mod reads; test_audit.lua holds the names
	-- and the flags of the rules' profiles against the game's.
	["scripts/settings/damage/damage_profile_templates"] = function()
		local templates = {}

		for name in ([[phosphor_pistol_m1_m1_dmg phosphor_pistol_backblast_explosion phosphor_burning
			default_flamer_assault default_flamer_assault_burst default_flamer_pistol_assault
			default_flamer_pistol_assault_double default_flamer_pistol_assault_burst
			default_flamer_pistol_assault_burst_double companion_servo_skull_flamer
			default_companion_servo_skull_lasgun_killshot improved_companion_servo_skull_lasgun_killshot
			shotgun_assault_burninating maul_2h_light_tank maul_2h_light_pushfollow maul_2h_heavy_tank
			maul_2h_light_smiter maul_2h_heavy_smiter maul_2h_p1_m1_special_shout default_warpfire_assault
			default_warpfire_assault_burst chordclaw_stab_bleed force_staff_ball saw_light_linesman_ap
			saw_light_smiter_ap saw_heavy_linesman_ap saw_heavy_sticky_ap saw_heavy_sticky_ap_rip
			light_combatsword_p2_special shotgun_p4_m2 light_combatsword frag_grenade bleeding light_crowbar_tank
			powermaul_explosion powermaul_explosion_outer powermaul_explosion_m2
			powermaul_explosion_outer_m2 ogryn_powermaul_explosion ogryn_powermaul_explosion_outer
			powermaul_shield_block_special powermaul_p3_pushfollow_special
			powermaul_p3_arc_chain_lightning_link_damage close_gauntlet_demolitions close_special_gauntlet_demolitions
			default_gauntlet_demolitions ogryn_thumper_p1_m2_close ogryn_thumper_p1_m2_close_instant
			ogryn_thumper_p1_m2_default ogryn_thumper_p1_m2_default_instant close_force_staff_demolition
			default_force_staff_demolition close_force_staff_p4_demolition force_staff_p4_demolition
			arc_grenade_chain_jump_damage dauntless_buff_drone adamant_companion_initial_pounce
			powermaul_p3_light_linesman powermaul_p3_light_tank powermaul_p3_light_smiter
			powermaul_p3_light_smiter_pushfollow powermaul_p3_heavy_tank powermaul_p3_heavy_smiter arc_grenade
			cryptic_discharge_explosion force_field_explosion_damage cryptic_overload_keystone_debuff_explosion
			arc_rifle_arc_chain_lightning_link_damage discharge_chain_jump_damage force_field_chain_jump_damage ogryn_push
			zealot_dash_impact ogryn_charge_impact ogryn_charge_impact_damage adamant_charge_impact slide_knockdown
			ogryn_dodge_impact push_test psyker_shield_stagger dauntless_whip dauntless_whip_flay
			hordes_buff_damage_reflection_hit hordes_buff_high_damage_reflection_hit zealot_throwing_knives
			psyker_throwing_knives psyker_throwing_knives_pierce psyker_throwing_knives_aimed
			psyker_throwing_knives_aimed_pierce psyker_throwing_knives_psychic_fortress frag_grenade_impact
			krak_grenade_impact fire_grenade_impact adamant_grenade_impact ogryn_grenade_impact ogryn_grenade_box_impact
			ogryn_grenade_box_cluster_impact ogryn_friendly_rock_impact broker_flash_grenade_impact
			broker_missile_launcher_impact
			default_lasgun_killshot default_meltagun_secondary heavy_powersword_active forcesword_force_slash_middle
			powermaul_weapon_special]]
			):gmatch("%S+") do
			templates[name] = { name = name }
		end

		templates.force_staff_ball.force_staff_primary = true
		templates.default_warpfire_assault_burst.force_staff_primary = true
		templates.saw_heavy_sticky_ap_rip.skip_on_hit_proc = true
		templates.powermaul_weapon_special.skip_on_hit_proc = true
		templates.powermaul_weapon_special.weapon_special = true
		templates.heavy_powersword_active.weapon_special = true
		templates.light_combatsword_p2_special.weapon_special = true
		templates.maul_2h_p1_m1_special_shout.weapon_special = true
		templates.powermaul_p3_pushfollow_special.weapon_special = true
		templates.forcesword_force_slash_middle.warp_slice = true
		templates.adamant_companion_initial_pounce.initial_pounce = true

		for name in ([[close_gauntlet_demolitions close_special_gauntlet_demolitions default_gauntlet_demolitions
			ogryn_thumper_p1_m2_close ogryn_thumper_p1_m2_close_instant ogryn_thumper_p1_m2_default
			ogryn_thumper_p1_m2_default_instant]]):gmatch("%S+") do
			templates[name].count_as_ranged_attack = true
		end

		return templates
	end,

	-- WeaponTraitTemplates and MasterItems: one blessing, Skullcrusher, as the trait "skullcrusher". Its tiers
	-- name what the game's buff template does.
	["scripts/settings/equipment/weapon_traits/weapon_trait_templates"] = function()
		local tier = { target_buff_data = { internal_buff_name = "increase_damage_received_while_staggered", max_stacks = 31 } }

		return { skullcrusher_template = { buffs = { skullcrusher_buff = { tier } } } }
	end,

	["scripts/backend/master_items"] = function()
		local items = { skullcrusher = { trait = "skullcrusher_template" } }

		return { get_cached = function()
			return items
		end }
	end,

	["scripts/extension_systems/health/health_extension_base"] = function()
		return true
	end,

	["scripts/extension_systems/health/health_extension"] = function()
		return {}
	end,

	["scripts/extension_systems/behavior/nodes/actions/bt_stagger_action"] = function()
		return true
	end,

	["scripts/ui/hud/elements/boss_health/hud_element_boss_health_settings"] = function()
		return {}
	end,

	["scripts/ui/hud/elements/hud_health_bar_logic"] = function()
		local HudHealthBarLogic = {}

		HudHealthBarLogic.__index = HudHealthBarLogic

		function HudHealthBarLogic:new(settings)
			return setmetatable({ settings = settings, fraction = 1 }, HudHealthBarLogic)
		end

		function HudHealthBarLogic:update(dt, t, fraction)
			self.fraction = fraction
		end

		function HudHealthBarLogic:animated_health_fractions()
			return self.fraction, self.fraction, 1
		end

		return HudHealthBarLogic
	end,

	-- The base class of HUD elements (scripts/ui/hud/elements/hud_element_base.lua), made with the
	-- env's class() so a subclass gets copies of its methods (class.lua:58-104). init keeps the fields
	-- the game's sets (lines 10-21) without a scenegraph or widgets; events go through
	-- Managers.event as there (lines 262-306). begin_update, update, end_update and draw only record
	-- that they ran, so a test sees whether UIHud called them.
	["scripts/ui/hud/elements/hud_element_base"] = function(env)
		local G = env.G
		local HudElementBase = G.class("HudElementBase")

		local function record(kind, self)
			env.calls[#env.calls + 1] = { kind = kind, args = { self } }
		end

		HudElementBase.init = function(self, parent, draw_layer, start_scale, definitions)
			self._definitions = definitions
			self._draw_layer = draw_layer
			self._parent = parent
			self._event_list = {}
			self._ui_scenegraph = { definition = definitions.scenegraph_definition, scale = start_scale }
			self._widgets, self._widgets_by_name = {}, {}
		end

		HudElementBase.set_visible = function() end

		HudElementBase.begin_update = function(self, dt, t, ui_renderer, render_settings)
			record("HudElementBase.begin_update", self)
			render_settings.start_layer = self._draw_layer
		end

		HudElementBase.update = function(self)
			record("HudElementBase.update", self)
		end

		HudElementBase.end_update = function(self)
			record("HudElementBase.end_update", self)
		end

		HudElementBase.draw = function(self, dt, t, ui_renderer, render_settings)
			record("HudElementBase.draw", self)
			render_settings.start_layer = self._draw_layer
		end

		HudElementBase.destroy = function(self, ui_renderer)
			self:_unregister_events()
			self.destroyed = true
		end

		HudElementBase._register_event = function(self, event_name, function_name)
			function_name = function_name or event_name

			G.Managers.event:register(self, event_name, function_name)

			self._event_list[event_name] = function_name
		end

		HudElementBase._unregister_event = function(self, event_name)
			G.Managers.event:unregister(self, event_name)

			self._event_list[event_name] = nil
		end

		HudElementBase._unregister_events = function(self)
			for event_name in pairs(self._event_list) do
				self:_unregister_event(event_name)
			end

			self._event_list = {}
		end

		return HudElementBase
	end,

	-- scripts/settings/ui/ui_workspace_settings.lua:3-16
	["scripts/settings/ui/ui_workspace_settings"] = function()
		return {
			screen = {
				scale = "fit",
				size = { 1920, 1080 },
				position = { 0, 0, 2 },
			},
		}
	end,

	["scripts/managers/ui/ui_font_settings"] = function()
		return defaults(function()
			return {
				font_type = "proxima_nova_bold",
				font_size = 18,
				text_color = { 255, 255, 255, 255 },
				default_text_color = { 255, 255, 255, 255 },
				offset = { 0, 0, 0 },
				text_horizontal_alignment = "left",
				text_vertical_alignment = "top",
			}
		end)
	end,

	-- DefaultPassStyles.text, with the keys UIFonts.get_font_options_by_style and the text pass's
	-- optional branches read (scripts/ui/default_pass_styles.lua:237-256, the body font settings'
	-- line spacing).
	["scripts/ui/default_pass_styles"] = function()
		return {
			text = {
				font_size = 24,
				font_type = "proxima_nova_bold",
				line_spacing = 1.2,
				drop_shadow = true,
				text_horizontal_alignment = "left",
				text_vertical_alignment = "top",
				debug_draw_box = false,
			},
		}
	end,

	-- UIFonts.get_font_options_by_style into the caller's map (scripts/managers/ui/ui_fonts.lua:
	-- 44-79), with Gui's alignments as "h_" and "v_" names, as support/draw_stubs.lua has them.
	["scripts/managers/ui/ui_fonts"] = function()
		return {
			get_font_options_by_style = function(style, destination)
				destination.line_spacing = style.line_spacing
				destination.character_spacing = style.character_spacing
				destination.horizontal_alignment = "h_" .. style.text_horizontal_alignment
				destination.vertical_alignment = "v_" .. style.text_vertical_alignment
				destination.shadow = style.drop_shadow

				return destination
			end,
		}
	end,

	["scripts/settings/ui/ui_hud_settings"] = function()
		return defaults(function()
			return { 255, 255, 255, 255 }
		end)
	end,

	["scripts/managers/ui/ui_renderer"] = function(env)
		return {
			draw_text = recorder(env, "UIRenderer.draw_text"),
		}
	end,

	-- create_definition builds content and style from the passes like
	-- UIWidget.add_definition_pass does (scripts/managers/ui/ui_widget.lua), without the
	-- default pass styles: a pass's style is copied to style[style_id], its value to
	-- content[value_id] and its content table to content[content_id]. A pass of a type with a
	-- default value and none of its own gets that default (ui_widget.lua:203-224,
	-- scripts/ui/default_pass_values.lua): a texture pass the placeholder material, which draws
	-- until the code clears it.
	["scripts/managers/ui/ui_widget"] = function(env)
		local clone = env.deep_clone
		local placeholder = "content/ui/materials/base/ui_default_base"
		local default_values = {
			texture = placeholder,
			texture_uv = placeholder,
			rotated_texture = placeholder,
			multi_texture = placeholder,
			text = "placeholder_text",
		}

		return {
			create_definition = function(passes, scenegraph_id, content_overrides, size, style_overrides)
				local content, style, definition_passes = {}, {}, {}

				for i = 1, #passes do
					local pass = passes[i]
					local content_id = pass.content_id

					if pass.content then
						content_id = content_id or "content_id_" .. i
						content[content_id] = pass.content
					elseif content_id then
						content[content_id] = content[content_id] or {}
					end

					local style_id = pass.style_id or (pass.style and "style_id_" .. i) or nil

					if style_id then
						style[style_id] = pass.style and clone(pass.style) or style[style_id] or {}
					end

					local default_value = default_values[pass.pass_type]
					local value_id = pass.value_id or ((pass.value ~= nil or default_value ~= nil) and "value_id_" .. i) or
						nil

					if value_id then
						local target = content_id and content[content_id] or content
						local value = pass.value

						if type(value) == "table" then
							value = clone(value)
						end

						if default_value ~= nil and not value then
							value = target[value_id] or default_value
						end

						if value ~= nil then
							target[value_id] = value
						end
					end

					definition_passes[i] = {
						pass_type = pass.pass_type,
						value_id = value_id,
						style_id = style_id,
						content_id = content_id,
						change_function = pass.change_function,
						visibility_function = pass.visibility_function,
					}
				end

				for k, v in pairs(content_overrides or {}) do
					content[k] = v
				end

				for k, v in pairs(style_overrides or {}) do
					style[k] = v
				end

				return {
					passes = definition_passes,
					scenegraph_id = scenegraph_id,
					content = content,
					size = size,
					style = style,
				}
			end,
		}
	end,
}
