-- Hooks that only some features need are registered the first time a feature needs them, and
-- afterwards only switched with it: DMF can't remove a hook, and every call through one costs a
-- dispatch and an allocation.

local MOD_DIR = "Healthbars/scripts/mods/Healthbars/"

local function load(t, settings, game_mode, is_server, renderer)
	local env = t.Env.new({ settings = settings, persistent = { Healthbars = { dev = { renderer = renderer } } } })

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

local RAGER_WITH_DAMAGE_NUMBERS = {
	show_damage_numbers = true,
	renegade_berzerker_enabled = true,
	renegade_berzerker_show_healthbar = true,
	renegade_berzerker_show_damage_numbers = true,
}

return {
	{ "nothing optional is hooked while no feature needs it", function(t)
		local env = load(t, { renegade_berzerker_enabled = true, renegade_berzerker_show_healthbar = true })

		env.mod.on_enabled()

		t.eq(count(env, "hook_safe", "AttackReportManager", "add_attack_result"), 0)
		t.eq(count(env, "hook_safe", "BtStaggerAction", "enter"), 0)
		t.eq(count(env, "hook_safe", "BtStaggerAction", "leave"), 0)
	end },

	{ "damage numbers on an enabled enemy hook the attack reports on a client", function(t)
		local env = load(t, RAGER_WITH_DAMAGE_NUMBERS, nil, false)

		env.mod.on_enabled()

		t.eq(count(env, "hook_safe", "AttackReportManager", "add_attack_result"), 1)
		t.eq(count(env, "hook_safe", "BtStaggerAction", "enter"), 0)
	end },

	{ "the host doesn't need the attack reports for damage numbers", function(t)
		local env = load(t, RAGER_WITH_DAMAGE_NUMBERS, nil, true)

		env.mod.on_enabled()

		t.eq(count(env, "hook_safe", "AttackReportManager", "add_attack_result"), 0)
	end },

	{ "Path R reads the attack report ring and never hooks the attack reports", function(t)
		local env = load(t, RAGER_WITH_DAMAGE_NUMBERS, nil, false, "r")

		env.mod.on_enabled()

		t.eq(count(env, "hook_safe", "AttackReportManager", "add_attack_result"), 0)
	end },

	{ "switching to Path R switches the attack report hook off, and back on with the markers", function(t)
		local env = load(t, RAGER_WITH_DAMAGE_NUMBERS, nil, false)

		env.mod.on_enabled()
		t.eq(count(env, "hook_safe", "AttackReportManager", "add_attack_result"), 1)

		t.eq(env.mod.dev_set_renderer("r"), true)
		t.eq(count(env, "hook_disable", "AttackReportManager", "add_attack_result"), 1)

		t.eq(env.mod.dev_set_renderer("markers"), true)
		t.eq(count(env, "hook_enable", "AttackReportManager", "add_attack_result"), 1)
		t.eq(count(env, "hook_safe", "AttackReportManager", "add_attack_result"), 1)
	end },

	{ "the armour-type info label alone doesn't hook the attack reports", function(t)
		local env = load(t, {
			show_armour_type = true,
			renegade_berzerker_enabled = true,
			renegade_berzerker_show_info_label = true,
			renegade_berzerker_info_label_content = "armour_type",
		})

		env.mod.on_enabled()

		t.eq(count(env, "hook_safe", "AttackReportManager", "add_attack_result"), 0)
	end },

	{ "the Psykhanium's full debug display, always as host, doesn't hook the attack reports", function(t)
		local env = load(t, { psykhanium_healthbar_behavior = "full_debug" }, "shooting_range", true)

		env.mod.on_enabled()

		t.eq(count(env, "hook_safe", "AttackReportManager", "add_attack_result"), 0)
	end },

	{ "Stagger is hooked once, then switched off and on with its setting", function(t)
		local env = load(t, {})

		env.mod.on_enabled()
		t.eq(count(env, "hook_safe", "BtStaggerAction", "enter"), 0)

		env.mod:set("stagger", true, true)
		t.eq(count(env, "hook_safe", "BtStaggerAction", "enter"), 1)
		t.eq(count(env, "hook_safe", "BtStaggerAction", "leave"), 1)

		env.mod:set("stagger", false, true)
		t.eq(count(env, "hook_disable", "BtStaggerAction", "enter"), 1)
		t.eq(count(env, "hook_disable", "BtStaggerAction", "leave"), 1)

		env.mod:set("stagger", true, true)
		t.eq(count(env, "hook_enable", "BtStaggerAction", "enter"), 1)
		t.eq(count(env, "hook_safe", "BtStaggerAction", "enter"), 1)
	end },

	{ "Path R draws no stagger state: Stagger hooks nothing while it draws the bars, the switch switches them", function(t)
		local env = load(t, { stagger = true }, nil, nil, "r")

		env.mod.on_enabled()
		t.eq(count(env, "hook_safe", "BtStaggerAction", "enter"), 0)
		t.eq(count(env, "hook_safe", "BtStaggerAction", "leave"), 0)

		-- Back to the markers: hooked now; to Path R again: switched off.
		t.eq(env.mod.dev_set_renderer("markers"), true)
		t.eq(count(env, "hook_safe", "BtStaggerAction", "enter"), 1)
		t.eq(count(env, "hook_safe", "BtStaggerAction", "leave"), 1)

		t.eq(env.mod.dev_set_renderer("r"), true)
		t.eq(count(env, "hook_disable", "BtStaggerAction", "enter"), 1)
		t.eq(count(env, "hook_disable", "BtStaggerAction", "leave"), 1)

		-- The setting changes nothing while Path R draws.
		env.mod:set("stagger", false, true)
		env.mod:set("stagger", true, true)
		t.eq(count(env, "hook_enable", "BtStaggerAction", "enter"), 0)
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
