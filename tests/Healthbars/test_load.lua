-- Every mod file loads in the test environment, and what it registers at load is what the
-- current version registers. A deliberate change to hooks or packages updates the expected lists
-- here in the same commit.

local MOD_DIR = "Healthbars/scripts/mods/Healthbars/"
-- 998ccc2's HealthbarMarker.lua, frozen as the tests' oracle (test_status_parity pins it).
local FROZEN_PATH = "tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua"

local function load_localization(env)
	local localization = env:load(MOD_DIR .. "Healthbars_localization.lua")

	env.mod._localization = localization

	return localization
end

local function load_main(env)
	load_localization(env)

	return env:load(MOD_DIR .. "Healthbars.lua")
end

-- Nil, or the path below `a` where `a` and `b` differ: numbers bit for bit (-0 is not 0), tables deep
-- with their keys on both sides, functions by type only (each load has its own closures).
local function differ(a, b)
	local ta = type(a)

	if ta ~= type(b) then
		return " (" .. ta .. " vs " .. type(b) .. ")"
	elseif ta == "number" then
		return not (a == b and (a ~= 0 or 1 / a == 1 / b)) and string.format(" (%.17g vs %.17g)", a, b) or nil
	elseif ta == "function" then
		return nil
	elseif ta ~= "table" then
		return a ~= b and " (" .. tostring(a) .. " vs " .. tostring(b) .. ")" or nil
	end

	for k, v in pairs(a) do
		local where = differ(v, b[k])

		if where then
			return "." .. tostring(k) .. where
		end
	end

	for k in pairs(b) do
		if a[k] == nil then
			return "." .. tostring(k) .. " only in the second"
		end
	end

	return nil
end

-- The opcodes of a function's own bytecode, as luajit -bl lists them (not those of the functions it
-- defines).
local function opcodes(fn)
	local funcbc = require("jit.util").funcbc
	local names = require("jit.vmdef").bcnames
	local list = {}
	local pc = 1

	while true do
		local ins = funcbc(fn, pc)

		if not ins then
			return list
		end

		local op = bit.band(ins, 0xff)

		list[#list + 1] = (names:sub(op * 6 + 1, op * 6 + 6):gsub(" +$", ""))
		pc = pc + 1
	end
end

-- A function's upvalue by name, nil without one.
local function upvalue(fn, name)
	local i = 1

	while true do
		local key, value = debug.getupvalue(fn, i)

		if key == nil then
			return nil
		elseif key == name then
			return value
		end

		i = i + 1
	end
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

	-- Sanctification's term (increment 13) asks the game for its language at load
	-- (Application.user_setting) and, with one saved, for its term (Localize).
	{ "the localization loads with the saved language unset or set, and every entry but the enemies' names has the 12 languages", function(t)
		local languages = { "en", "de", "it", "es", "pl", "pt-br", "ja", "ko", "zh-cn", "zh-tw", "ru", "fr" }

		for _, language in ipairs({ false, "en", "de", "ja", "xx" }) do
			for _, term in ipairs({ false, "Sanctification" }) do
				local env = t.Env.new({ language = language or nil,
					localize = { loc_term_glossary_dauntless_holy_debuff = term or nil } })
				local localization = load_localization(env)
				local missing = {}
				-- The enemies' names come from the game, in its language: one entry each, which DMF shows in all.
				local breeds = dofile(t.root .. "tests/Healthbars/fixtures/breeds.lua")

				for key, entry in pairs(localization) do
					if breeds[key] then
						for lang in pairs(entry) do
							t.eq(lang, "en", key .. ": the name alone")
						end
					end

					for _, lang in ipairs(breeds[key] and { "en" } or languages) do
						if type(entry[lang]) ~= "string" then
							missing[#missing + 1] = key .. "." .. lang
						end
					end
				end

				table.sort(missing)
				t.eq(table.concat(missing, ", "), "", tostring(language) .. ", " .. tostring(term) .. ": missing texts")
				-- What DMF shows: the saved language's entry, with the game's term; else the English one.
				local shown = {
					de = term and "Sanctification anzeigen" or "Heiligung anzeigen",
					ja = term and "Sanctificationを表示" or "聖別を表示",
				}

				t.eq(env.mod:localize("sanctification"), shown[language] or "Show Sanctification")
			end
		end
	end },

	{ "the options load", function(t)
		local env = t.Env.new()

		load_localization(env)

		local data = env:load(MOD_DIR .. "Healthbars_data.lua")

		t.eq(data.name, "Healthbars")
		t.eq(data.is_togglable, true)
		t.eq(type(data.options.widgets), "table")
	end },

	{ "HealthbarsCore.lua loads, with its settings and boss bar functions", function(t)
		local env = t.Env.new()

		load_localization(env)

		local template = env:load(MOD_DIR .. "HealthbarsCore.lua")

		for _, name in ipairs({ "on_settings_changed", "update_vanilla_boss_indicator", "hide_vanilla_boss_indicator",
			"boss_indicators_shown", "create_vanilla_boss_indicator_definition" }) do
			t.eq(type(template[name]), "function", name)
		end
	end },

	-- The core keeps every key of 998ccc2's marker file, frozen as the tests' oracle, but the
	-- world-marker template's: the fields only the game's world-marker element reads (name,
	-- screen_clamp and check_line_of_sight, hud_element_world_markers.lua:42, 280, 289) and the three
	-- functions it calls (:126, 157, 231, 511). The next test compares the values it keeps.
	{ "HealthbarsCore.lua exports the keys of 998ccc2's marker file, less the world-marker template's six", function(t)
		local env = t.Env.new()

		load_localization(env)

		local live = env:load(MOD_DIR .. "HealthbarsCore.lua")
		local frozen = env:load(FROZEN_PATH)
		local template_only = { name = true, check_line_of_sight = true, screen_clamp = true,
			create_widget_defintion = true, on_enter = true, update_function = true }

		local function keys(tbl, leave_out)
			local list = {}

			for key in pairs(tbl) do
				if not (leave_out and leave_out[key]) then
					list[#list + 1] = tostring(key)
				end
			end

			table.sort(list)

			return list
		end

		for key in pairs(template_only) do
			t.ok(frozen[key] ~= nil, key .. " is the frozen template's")
		end

		-- The soft shadow's texture of Outlined numbers (issue 158) is the core's own.
		t.eq(type(live.soft_shadow_material), "function")
		t.same(keys(live, { soft_shadow_material = true }), keys(frozen, template_only))
	end },

	-- What Path R and the boss bars take from the core (HealthbarsRecords.lua's Records.new,
	-- HealthbarsDraw.lua's Draw.new, Healthbars.lua's boss definitions) against 998ccc2's marker file,
	-- frozen as the tests' oracle, which the twin, parity.lua and the status pair run with its own
	-- values. Both load in one environment, each with its own status engine and layout.
	{ "HealthbarsCore.lua exports the values of 998ccc2's marker file, the tests' frozen oracle", function(t)
		local env = t.Env.new()

		load_localization(env)
		-- The damage numbers' named colours, as the game's Color has them (color.lua).
		env.colors.yellow = { 255, 255, 0 }
		env.colors.orange = { 255, 165, 0 }

		local live = env:load(MOD_DIR .. "HealthbarsCore.lua")
		local frozen = env:load(FROZEN_PATH)

		-- Every field that is not a function: the template's values and its settings tables.
		for key, value in pairs(live) do
			if type(value) ~= "function" then
				t.eq(differ(value, frozen[key]), nil, key)
			end
		end

		for _, key in ipairs({ "size", "unit_node", "position_offset", "max_distance", "remove_on_death_duration",
			"damage_number_settings", "bar_settings", "fade_settings", "default_hit_zone_name", "LABEL_ENEMY_NAME" }) do
			t.ok(live[key] ~= nil, key .. " is exported")
		end

		t.eq(live.fade_settings.easing_function, frozen.fade_settings.easing_function, "the fade's easing")

		-- What the getters hand out.
		for _, name in ipairs({ "get_bar_style", "get_text_style", "get_armor_type_loc_keys" }) do
			t.eq(differ(live[name](), frozen[name]()), nil, name)
		end

		-- The damage numbers' colours by name, all three Path R's draw takes.
		local dns = live.damage_number_settings

		for _, key in ipairs({ "default_color", "weakspot_color", "crit_color" }) do
			local name = dns[key]

			t.eq(differ(live.named_color(name), frozen.named_color(name)), nil, "named_color " .. name)
		end

		-- The engine's poll interval and the layout's constants, ids and overhead grid.
		local Status, Layout = live.get_status()
		local FrozenStatus, FrozenLayout = frozen.get_status()

		t.ok(Status ~= FrozenStatus and Layout ~= FrozenLayout, "an engine and a layout per load")
		t.eq(Status.POLL_INTERVAL, FrozenStatus.POLL_INTERVAL, "Status.POLL_INTERVAL")

		for key, value in pairs(Layout) do
			if type(value) ~= "function" and key ~= "counters" then
				t.eq(differ(value, FrozenLayout[key]), nil, "Layout." .. key)
			end
		end

		t.eq(differ(Layout.overhead_grid(live.size[1], live.size[2]),
			FrozenLayout.overhead_grid(frozen.size[1], frozen.size[2])), nil, "the overhead grid")

		-- The boss bar indicator definitions Healthbars.lua makes: the single bar's, the two side by
		-- side, and the on-demand bars' of Darktide 1.14 on their node with Healthbars' mark.
		for _, args in ipairs({ { 305, 0 }, { 228, -38.5 }, { 228, 38.5 },
			{ 228, 0, "extra_anchor_center", { healthbars_dynamic = true } } }) do
			local label = string.format("boss definition (%s, %s, %s)", args[1], args[2], tostring(args[3]))
			local a = live.create_vanilla_boss_indicator_definition(args[1], args[2], args[3], args[4])
			local b = frozen.create_vanilla_boss_indicator_definition(args[1], args[2], args[3], args[4])
			local BossAdditions = dofile(t.root .. "tests/Healthbars/support/boss_additions.lua")

			-- Issue 158's two passes, which the frozen file has not.
			t.eq(BossAdditions.definition_problem(a), nil, label)
			a = BossAdditions.without(a)

			t.eq(differ(a.content, b.content), nil, label .. ".content")
			t.eq(differ(a.style, b.style), nil, label .. ".style")
			t.eq(a.scenegraph_id, b.scenegraph_id, label .. " node")
			t.eq(#a.passes, #b.passes, label .. " passes")

			for p = 1, #b.passes do
				local pa, pb = a.passes[p] or {}, b.passes[p]

				t.same({ pa.pass_type, pa.style_id, pa.value_id }, { pb.pass_type, pb.style_id, pb.value_id },
					label .. " pass " .. p)
			end
		end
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
			"hook_safe HudElementBossHealth event_boss_hud_update_dynamic_bar_anchors",
			"hook_safe HealthExtension init",
			"hook_safe HuskHealthExtension init",
			"hook HudElementWorldMarkers event_add_world_marker_unit",
		})
		-- The stagger hooks are registered only once their setting is on, and nothing hooks the attack
		-- reports (test_hooks.lua).
	end },

	{ "the boss bar update hook returns at once for an inactive element, which it does not track", function(t)
		local env = t.Env.new()

		load_main(env)

		local update

		for i = 1, #env.calls do
			local call = env.calls[i]

			if call.kind == "hook_safe" and call.args[1] == "HudElementBossHealth" and call.args[2] == "update" then
				update = call.args[3]
			end
		end

		-- Inactive: nothing but the flag is read (any other read raises).
		local inactive = setmetatable({ _is_active = false }, {
			__index = function(_, key)
				error("read of " .. tostring(key), 2)
			end,
		})

		update(inactive, 1 / 60)
		t.eq(env.mod._boss_health_element, nil)

		local active = { _is_active = true, _widget_groups = {}, _active_targets_array = {} }

		update(active, 1 / 60)
		t.eq(env.mod._boss_health_element, active)
		update(inactive, 1 / 60)
		t.eq(env.mod._boss_health_element, active, "an inactive element keeps the tracked one")

		-- Without the field (a patch that renamed it) the element is updated as before.
		local renamed = { _widget_groups = {}, _active_targets_array = {} }

		update(renamed, 1 / 60)
		t.eq(env.mod._boss_health_element, renamed)
	end },

	{ "the boss bars' per-frame functions build no table, closure or string (no TNEW, TDUP, FNEW, CAT)", function(t)
		local env = t.Env.new()

		load_main(env)

		local update

		for i = 1, #env.calls do
			local call = env.calls[i]

			if call.kind == "hook_safe" and call.args[1] == "HudElementBossHealth" and call.args[2] == "update" then
				update = call.args[3]
			end
		end

		local template = env:load(MOD_DIR .. "HealthbarsCore.lua")
		local Status, Layout = template.get_status()
		-- The top bars' name and mark mover and the trampoline that calls it from vanilla's draw, through
		-- the persistent table the update hook's functions share (increment 8i).
		local boss_marks = env.persistent.Healthbars and env.persistent.Healthbars.boss_marks or {}
		local move_boss_top = boss_marks.move
		-- Upvalue chains from the update hook; `print` stands in for a missing link, so a lookup fails as
		-- "not found" instead of raising.
		local function chain(fn, ...)
			for i = 1, select("#", ...) do
				fn = upvalue(fn or print, (select(i, ...)))
			end

			return fn
		end

		-- The update hook, the boss bar's update with its first gate, a top bar's row key, the move of
		-- bars 3 and 4 below grudge marks (a group, and each of its widgets), and the writer, whose early
		-- return is the quiet frame's path, with its packing, name rule, row scale and slot positions; the
		-- warnings before an effect's end after a poll, Brittleness's share and the icons' pulse (#160);
		-- the top bars' layout decisions, the move of the boss HUD and its readers and writers, the
		-- restores, and the draw-time mover with its trampoline (8i). Each with a count its code is
		-- above, so that a stub fails the check.
		local set_tag_symbol = upvalue(upvalue(update, "BossNumbers").on_marker_added, "set_tag_symbol")
		local functions = {
			{ "the update hook", update, 20 },
			{ "update_vanilla_boss_indicator", template.update_vanilla_boss_indicator, 20 },
			{ "boss_indicators_shown", template.boss_indicators_shown, 8 },
			{ "boss_name_left", upvalue(template.update_vanilla_boss_indicator, "boss_name_left"), 20 },
			{ "push_boss_group", upvalue(update, "push_boss_group"), 10 },
			{ "push_boss_widget", upvalue(upvalue(update, "push_boss_group") or print, "push_boss_widget"), 20 },
			{ "Layout.apply_boss", Layout.apply_boss, 20 },
			{ "Layout.pack_boss", Layout.pack_boss, 20 },
			{ "Layout.boss_name_mode", Layout.boss_name_mode, 20 },
			{ "Layout.boss_row_scale", Layout.boss_row_scale, 6 },
			{ "place_boss_slots", upvalue(Layout.apply_boss, "place_boss_slots"), 20 },
			{ "Status.warn_step", Status.warn_step, 30 },
			{ "half_ends", upvalue(Status.warn_step, "half_ends"), 30 },
			{ "Layout.pulse_boss", Layout.pulse_boss, 30 },
			{ "Layout.pulse", Layout.pulse, 4 },
			{ "template.refresh_boss_status", template.refresh_boss_status, 8 },
			{ "the hook's refresh_boss_status", upvalue(update, "refresh_boss_status"), 8 },
			{ "boss_top_mode", upvalue(update, "boss_top_mode"), 40 },
			{ "boss_lower_line", upvalue(update, "boss_lower_line"), 10 },
			{ "top_group_need", upvalue(update, "top_group_need"), 15 },
			{ "boss_push_record", upvalue(update, "boss_push_record"), 5 },
			{ "restore_boss_top_group", upvalue(update, "restore_boss_top_group"), 10 },
			{ "update_boss_push", upvalue(update, "update_boss_push"), 40 },
			{ "boss_occupant_bottom", chain(update, "update_boss_push", "boss_occupant_bottom"), 15 },
			{ "compass_first_show", chain(update, "update_boss_push", "boss_occupant_bottom", "compass_first_show"), 15 },
			{ "set_boss_push", chain(update, "update_boss_push", "set_boss_push"), 20 },
			{ "block_boss_push", chain(update, "update_boss_push", "set_boss_push", "block_boss_push"), 15 },
			{ "get_scenegraph", chain(update, "update_boss_push", "set_boss_push", "get_scenegraph"), 4 },
			{ "boss_toughness_bar", chain(update, "boss_top_mode", "boss_toughness_bar"), 6 },
			{ "marks_movable", chain(update, "boss_top_mode", "marks_movable"), 10 },
			{ "restore_boss_name", chain(update, "boss_top_mode", "restore_boss_name"), 6 },
			{ "restore_boss_marks", chain(update, "boss_top_mode", "restore_boss_marks"), 8 },
			{ "move_boss_top", move_boss_top, 40 },
			{ "move_mark", upvalue(move_boss_top or print, "move_mark"), 15 },
			{ "boss_marks_dy", upvalue(move_boss_top or print, "boss_marks_dy"), 15 },
			{ "the trampoline", boss_marks.trampoline, 6 },
			-- The boss numbers (#370): a dead boss's bar, and what the game's draw calls on a numbered tag.
			{ "update_dead_boss_bar", chain(update, "update_dead_boss_bar"), 8 },
			{ "write_name", chain(update, "update_dead_boss_bar", "write_name"), 6 },
			{ "number_of", chain(update, "update_dead_boss_bar", "number_of"), 8 },
			{ "pick_icon", chain(set_tag_symbol, "pick_icon"), 8 },
			{ "pick_fitted_icon", chain(set_tag_symbol, "pick_fitted_icon"), 20 },
			{ "the trampoline the installer puts on",
				chain(update, "boss_top_mode", "marks_movable", "MARK_TRAMPOLINE"), 6 },
		}

		-- The mover in the persistent table is this load's, and the one trampoline is the one the hook's
		-- functions compare with.
		t.eq(chain(update, "boss_top_mode", "marks_movable", "MARK_TRAMPOLINE"), boss_marks.trampoline,
			"the trampoline in the persistent table")
		t.eq(chain(update, "boss_top_mode", "marks_movable", "boss_marks"), boss_marks, "the persistent table")
		local banned = { TNEW = true, TDUP = true, FNEW = true, CAT = true }

		for _, entry in ipairs(functions) do
			t.ok(type(entry[2]) == "function", entry[1] .. " not found")

			local ops = opcodes(entry[2])

			t.ok(#ops > entry[3], entry[1] .. ": " .. #ops .. " instructions")

			for pc = 1, #ops do
				t.ok(not banned[ops[pc]], entry[1] .. ": " .. ops[pc] .. " at " .. pc)
			end
		end

		-- The check sees them.
		t.eq(opcodes(function()
			return { "a" .. tostring(t) }
		end)[1], "TNEW")
	end },

	{ "the main file registers Path R's element once; a mission's player HUD gets it, whatever session flag an older load left", function(t)
		local env = t.Env.new()

		load_main(env)

		local calls = env:calls_of("register_hud_element")

		t.eq(#calls, 1)

		local settings = calls[1].args[1]
		local fields = {}

		for k, v in pairs(settings) do
			fields[k] = v
		end

		t.eq(type(fields.validation_function), "function")
		fields.validation_function = nil
		t.same(fields, {
			class_name = "HudElementHealthbarsOverhead",
			filename = "Healthbars/scripts/mods/Healthbars/HudElementHealthbarsOverhead",
			use_hud_scale = true,
			visibility_groups = { "alive", "communication_wheel", "player_in_danger_zone" },
		})
		t.eq(rawget(env.mod, "_renderer"), nil, "no renderer switch")
		t.eq(rawget(env.mod, "dev_set_renderer"), nil)
		t.eq(env.mod._hb_runtime.element_settings, settings)
		t.eq(env.mod._hb_runtime.records, false, "Path R built nothing")

		-- A mission's player HUD: no renderer name in its params (ui_manager.lua:464-477), a game mode
		-- other than a hub's.
		local function mission(mod_env)
			mod_env.G.Managers.state.game_mode = {
				game_mode_name = function()
					return "coop_complete_objective"
				end,
			}
		end

		mission(env)
		t.eq(settings.validation_function({ peer_id = "me", local_player_id = 1 }), true, "a mission's player HUD")

		-- The session flag a load with the renderer switch left for a reload (persistent tables outlast
		-- it) changes nothing.
		env = t.Env.new({ persistent = { Healthbars = { dev = { renderer = "markers" } } } })
		load_main(env)
		mission(env)
		t.eq(rawget(env.mod, "_renderer"), nil)
		settings = env:calls_of("register_hud_element")[1].args[1]
		t.eq(settings.validation_function({ peer_id = "me", local_player_id = 1 }), true, "the session flag \"markers\"")
	end },

	{ "Path R's natives give a status slot's text options as the game's text pass takes them, and the camera's functions for the fade behind other enemies", function(t)
		t.need_game_source()

		-- The runtime keeps the natives function Healthbars.lua hands it; the runtime's file gets a line
		-- that hands it to the test too.
		local runtime_path = MOD_DIR .. "HealthbarsRuntime.lua"
		local file = assert(io.open(t.root .. runtime_path, "rb"))
		local text = file:read("*a"):gsub("\r\n", "\n")

		file:close()

		local line = "function Runtime.new(deps)\n"
		local at = text:find(line, 1, true)

		t.ok(at, "Runtime.new's line")
		text = text:sub(1, at + #line - 1) .. "\tHB_TEST_NATIVES = deps.natives\n" .. text:sub(at + #line)

		-- The game's own UIFonts and DefaultPassStyles, over the font settings' stand-in with the game's
		-- body style, which DefaultPassStyles.text clones (scripts/managers/ui/ui_font_settings.lua:131-137).
		local font_settings = dofile(t.root .. "tests/Healthbars/support/game_modules.lua")["scripts/managers/ui/ui_font_settings"]()

		font_settings.body = { font_size = 24, font_type = "proxima_nova_bold", line_spacing = 1.2 }

		local env = t.Env.new({
			sources = { [runtime_path] = text },
			modules = { ["scripts/managers/ui/ui_font_settings"] = font_settings },
			game_modules = { "scripts/managers/ui/ui_fonts", "scripts/ui/default_pass_styles" },
		})
		local Gui = env.G.Gui

		Gui.HorizontalAlignLeft, Gui.HorizontalAlignCenter, Gui.HorizontalAlignRight = "h_left", "h_center", "h_right"
		Gui.VerticalAlignTop, Gui.VerticalAlignCenter, Gui.VerticalAlignBottom = "v_top", "v_center", "v_bottom"
		load_main(env)

		-- What the fade behind other enemies takes of the camera and its rotation (HealthbarsCover.lua): the engine's
		-- own functions, each under its name.
		env.G.Camera.vertical_fov = function() end
		env.G.Quaternion.right = function() end
		env.G.Quaternion.up = function() end

		local natives = rawget(env.G, "HB_TEST_NATIVES")()

		t.eq(natives.Camera_vertical_fov, env.G.Camera.vertical_fov)
		t.eq(natives.Quaternion_right, env.G.Quaternion.right)
		t.eq(natives.Quaternion_up, env.G.Quaternion.up)
		t.eq(natives.Quaternion_forward, env.G.Quaternion.forward)

		local default_text = env.G.require("scripts/ui/default_pass_styles").text

		for _, case in ipairs({ { "right", "bottom", "h_right", "v_bottom" }, { "center", "center", "h_center", "v_center" } }) do
			local options, style = natives.status_text_options(case[1], case[2])
			local keys = {}

			for key, value in pairs(options) do
				keys[#keys + 1] = key .. "=" .. tostring(value)
			end

			table.sort(keys)
			-- UIFonts.get_font_options_by_style's five keys (ui_fonts.lua:55-61), character_spacing nil.
			t.eq(table.concat(keys, " "), "horizontal_alignment=" .. case[3] .. " line_spacing=1.2 shadow=true " ..
				"vertical_alignment=" .. case[4], case[1])
			t.eq(style.text_horizontal_alignment, case[1])
			t.eq(style.text_vertical_alignment, case[2])
			-- The text pass's optional branches stay off, as for the world markers' slots.
			t.eq(style.material, nil)
			t.eq(style.text_fit_with, nil)
			t.eq(style.box_color, nil)
			t.eq(style.debug_draw_box, false)
			t.ok(style ~= default_text, "a clone")
		end

		t.eq(default_text.text_horizontal_alignment, "left", "the game's style is left as it was")
		t.eq(default_text.text_vertical_alignment, "top")
	end },
}
