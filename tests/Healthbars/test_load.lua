-- Every mod file loads in the test environment, and what it registers at load is what the
-- current version registers. A deliberate change to hooks, packages or widget passes updates
-- the expected lists here in the same commit.

local MOD_DIR = "Healthbars/scripts/mods/Healthbars/"

local function load_localization(env)
	local localization = env:load(MOD_DIR .. "Healthbars_localization.lua")

	env.mod._localization = localization

	return localization
end

local function load_main(env)
	load_localization(env)

	return env:load(MOD_DIR .. "Healthbars.lua")
end

local function hook_list(env)
	local result = {}

	for i = 1, #env.calls do
		local call = env.calls[i]

		if call.kind == "hook" or call.kind == "hook_safe" or call.kind == "hook_origin" or
			call.kind == "hook_require" then
			local target = call.args[1]

			if type(target) == "table" then
				target = "<table>"
			end

			result[#result + 1] = call.kind .. " " .. tostring(target) .. (call.kind == "hook_require" and "" or
				" " .. tostring(call.args[2]))
		end
	end

	return result
end

return {
	{ "the .mod file registers the mod files and its packages", function(t)
		local env = t.Env.new()
		local spec = env:load("Healthbars/Healthbars.mod")

		t.eq(type(spec.run), "function")
		spec.run()

		local new_mod = env:calls_of("new_mod")

		t.eq(#new_mod, 1)
		t.eq(new_mod[1].mod, "Healthbars")
		t.same(new_mod[1].args[1], {
			mod_script = "Healthbars/scripts/mods/Healthbars/Healthbars",
			mod_data = "Healthbars/scripts/mods/Healthbars/Healthbars_data",
			mod_localization = "Healthbars/scripts/mods/Healthbars/Healthbars_localization",
		})
		t.same(spec.packages, {
			"packages/ui/hud/player_weapon/player_weapon",
			"packages/ui/views/inventory_background_view/inventory_background_view",
			"packages/ui/views/character_appearance_view/character_appearance_view",
			"packages/ui/material_sets/circumstances",
		})
	end },

	{ "the localization loads and every entry has an English text", function(t)
		local env = t.Env.new()
		local localization = load_localization(env)
		local missing = {}

		for key, entry in pairs(localization) do
			if type(entry) ~= "table" or type(entry.en) ~= "string" then
				missing[#missing + 1] = key
			end
		end

		table.sort(missing)
		t.eq(table.concat(missing, ", "), "", "entries without an English text")
	end },

	{ "the options load", function(t)
		local env = t.Env.new()

		load_localization(env)

		local data = env:load(MOD_DIR .. "Healthbars_data.lua")

		t.eq(data.name, "Healthbars")
		t.eq(data.is_togglable, true)
		t.eq(type(data.options.widgets), "table")
	end },

	{ "the marker template loads", function(t)
		local env = t.Env.new()

		load_localization(env)

		local template = env:load(MOD_DIR .. "HealthbarMarker.lua")

		t.eq(template.name, "custom_healthbar")

		for _, name in ipairs({ "create_widget_defintion", "on_enter", "update_function", "on_settings_changed",
			"update_vanilla_boss_indicator", "hide_vanilla_boss_indicator" }) do
			t.eq(type(template[name]), "function", name)
		end
	end },

	{ "the marker widget has its 39 passes", function(t)
		local env = t.Env.new()

		load_localization(env)

		local template = env:load(MOD_DIR .. "HealthbarMarker.lua")
		local definition = template.create_widget_defintion(template, "pivot")

		t.eq(#definition.passes, 39)
	end },

	{ "the main file loads and registers its hooks", function(t)
		local env = t.Env.new()

		load_main(env)

		t.eq(type(env.mod.on_setting_changed), "function")
		t.eq(type(env.mod.on_enabled), "function")
		t.eq(type(env.mod.on_disabled), "function")
		t.same(hook_list(env), {
			"hook_safe HudElementWorldMarkers init",
			"hook_safe HudElementWorldMarkers destroy",
			"hook_safe HudElementBossHealth destroy",
			"hook_require scripts/ui/hud/elements/boss_health/hud_element_boss_health_definitions",
			"hook_safe HudElementBossHealth update",
			"hook_safe BtStaggerAction enter",
			"hook_safe BtStaggerAction leave",
			"hook_safe HealthExtension init",
			"hook_safe HuskHealthExtension init",
			"hook_safe AttackReportManager add_attack_result",
			"hook HudElementWorldMarkers event_add_world_marker_unit",
		})
	end },
}
