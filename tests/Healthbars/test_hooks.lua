-- Hooks that only some features need are registered the first time a feature needs them, and
-- afterwards only switched with it: DMF can't remove a hook, and every call through one costs a
-- dispatch and an allocation.

local MOD_DIR = "Healthbars/scripts/mods/Healthbars/"

local function load(t, settings, game_mode, is_server)
	local env = t.Env.new({ settings = settings })

	if game_mode then
		env.G.Managers.state.game_mode = {
			game_mode_name = function()
				return game_mode
			end,
		}
	end

	if is_server ~= nil then
		env.G.Managers.state.game_session = {
			is_server = function()
				return is_server
			end,
		}
	end

	-- The engine's lookup and the class, without which the client's estimate has no hook
	-- (test_stagger.lua).
	env.G.Unit.index_by_animation_event = function() end
	env.G.CLASS = { AnimationSystem = {} }
	env.mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")
	env:load(MOD_DIR .. "Healthbars.lua")

	return env
end

-- How often the mod called `kind` (hook_safe, hook_enable, hook_disable) for target.method.
local function count(env, kind, target, method)
	local n = 0

	for i = 1, #env.calls do
		local call = env.calls[i]

		if call.kind == kind and call.args[1] == target and call.args[2] == method then
			n = n + 1
		end
	end

	return n
end

-- How often the mod called anything for AttackReportManager: a hook of any kind, an enable or a
-- disable.
local function attack_report_calls(env)
	local n = 0

	for i = 1, #env.calls do
		if env.calls[i].args[1] == "AttackReportManager" then
			n = n + 1
		end
	end

	return n
end

local RAGER_WITH_DAMAGE_NUMBERS = {
	show_damage_numbers = true,
	renegade_berzerker_enabled = true,
	renegade_berzerker_show_healthbar = true,
	renegade_berzerker_show_damage_numbers = true,
}

-- The hook the mod registered for target.method (the last hook_safe call's function).
local function hook_of(env, target, method)
	local found

	for i = 1, #env.calls do
		local call = env.calls[i]

		if call.kind == "hook_safe" and call.args[1] == target and call.args[2] == method then
			found = call.args[3]
		end
	end

	return found
end

return {
	{ "nothing optional is hooked while no feature needs it", function(t)
		local env = load(t, { renegade_berzerker_enabled = true, renegade_berzerker_show_healthbar = true })

		env.mod.on_enabled()

		t.eq(count(env, "hook_safe", "AttackReportManager", "add_attack_result"), 0)
		t.eq(count(env, "hook_safe", "BtStaggerAction", "enter"), 0)
		t.eq(count(env, "hook_safe", "BtStaggerAction", "leave"), 0)
		t.eq(count(env, "hook_safe", "AnimationSystem", "rpc_minion_anim_event"), 0)
	end },

	-- Path R reads the attack reports from the manager's own ring (HealthbarsRecords.lua, on_report),
	-- so nothing hooks AttackReportManager: no setting, peer or game mode, at load, when the mod is
	-- enabled or when a setting changes (which syncs the optional hooks again).
	{ "the attack reports are never hooked: host or client, numbers on or off, before and after enabling", function(t)
		local cases = 0

		for _, is_server in ipairs({ true, false }) do
			for _, case in ipairs({
				{ "damage numbers on", RAGER_WITH_DAMAGE_NUMBERS },
				{ "damage numbers off", { renegade_berzerker_enabled = true, renegade_berzerker_show_healthbar = true } },
				{ "the armour-type info label", {
					show_armour_type = true,
					renegade_berzerker_enabled = true,
					renegade_berzerker_show_info_label = true,
					renegade_berzerker_info_label_content = "armour_type",
				} },
				{ "the Psykhanium's full debug display", { psykhanium_healthbar_behavior = "full_debug" }, "shooting_range" },
			}) do
				local where = case[1] .. (is_server and ", host" or ", client")
				local env = load(t, case[2], case[3], is_server)

				t.eq(attack_report_calls(env), 0, where .. ": loaded")
				env.mod.on_enabled()
				t.eq(attack_report_calls(env), 0, where .. ": enabled")
				env.mod:set("show_damage_numbers", true, true)
				env.mod:set("renegade_berzerker_show_damage_numbers", true, true)
				t.eq(attack_report_calls(env), 0, where .. ": damage numbers turned on")
				cases = cases + 1
			end
		end

		t.eq(cases, 8)
	end },

	{ "Stagger is hooked once, then switched off and on with its setting", function(t)
		local env = load(t, {})

		env.mod.on_enabled()
		t.eq(count(env, "hook_safe", "BtStaggerAction", "enter"), 0)

		env.mod:set("stagger", true, true)
		t.eq(count(env, "hook_safe", "BtStaggerAction", "enter"), 1)
		t.eq(count(env, "hook_safe", "BtStaggerAction", "leave"), 1)
		t.eq(count(env, "hook_safe", "AnimationSystem", "rpc_minion_anim_event"), 1)

		env.mod:set("stagger", false, true)
		t.eq(count(env, "hook_disable", "BtStaggerAction", "enter"), 1)
		t.eq(count(env, "hook_disable", "BtStaggerAction", "leave"), 1)
		t.eq(count(env, "hook_disable", "AnimationSystem", "rpc_minion_anim_event"), 1)

		env.mod:set("stagger", true, true)
		t.eq(count(env, "hook_enable", "BtStaggerAction", "enter"), 1)
		t.eq(count(env, "hook_safe", "BtStaggerAction", "enter"), 1)
		t.eq(count(env, "hook_enable", "AnimationSystem", "rpc_minion_anim_event"), 1)
		t.eq(count(env, "hook_safe", "AnimationSystem", "rpc_minion_anim_event"), 1)
	end },

	{ "Stagger on at the start is hooked once; its hooks record the end time, and the setting switches them", function(t)
		local env = load(t, { stagger = true })

		env.mod.on_enabled()
		t.eq(count(env, "hook_safe", "BtStaggerAction", "enter"), 1)
		t.eq(count(env, "hook_safe", "BtStaggerAction", "leave"), 1)

		-- The hooks record the host's end time, which the status engine's Stagger source reads.
		hook_of(env, "BtStaggerAction", "enter")(nil, "staggered", nil, nil, { stagger_time = 7 })
		t.eq(env.mod._stagger_end_times.staggered, 7, "the end time")
		hook_of(env, "BtStaggerAction", "leave")(nil, "staggered")
		t.eq(env.mod._stagger_end_times.staggered, nil, "gone at the leave")

		-- The setting switches them.
		env.mod:set("stagger", false, true)
		t.eq(count(env, "hook_disable", "BtStaggerAction", "enter"), 1)
		t.eq(count(env, "hook_disable", "BtStaggerAction", "leave"), 1)
		env.mod:set("stagger", true, true)
		t.eq(count(env, "hook_enable", "BtStaggerAction", "enter"), 1)
		t.eq(count(env, "hook_enable", "BtStaggerAction", "leave"), 1)
		t.eq(count(env, "hook_safe", "BtStaggerAction", "enter"), 1)
	end },

	{ "re-enabling the mod switches off the hooks whose feature is off", function(t)
		local env = load(t, { stagger = true })

		env.mod.on_enabled()
		env.mod:set("stagger", false, true)
		t.eq(count(env, "hook_disable", "BtStaggerAction", "enter"), 1)

		-- DMF disables all of the mod's hooks, then enables all of them again
		-- (dmf/scripts/mods/dmf/modules/core/toggling.lua:12-22).
		env.mod._enabled = false
		env.mod.on_disabled()
		env.mod._enabled = true
		env.mod.on_enabled()

		t.eq(count(env, "hook_disable", "BtStaggerAction", "enter"), 2)
		t.eq(count(env, "hook_safe", "BtStaggerAction", "enter"), 1)
	end },
}
