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

	["scripts/managers/ui/ui_widget"] = function()
		return {
			create_definition = function(passes, scenegraph_id, content, size, style)
				return {
					passes = passes,
					scenegraph_id = scenegraph_id,
					content = content or {},
					size = size,
					style = style or {},
				}
			end,
		}
	end,
}
