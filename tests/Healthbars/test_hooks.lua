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
	{ "the twin's copy of the attack-report hook leaves the caches the real hook leaves", function(t)
		local env = load(t, RAGER_WITH_DAMAGE_NUMBERS, nil, false)

		env.mod.on_enabled()

		local hook = hook_of(env, "AttackReportManager", "add_attack_result")
		local copy = dofile(t.root .. "tests/Healthbars/support/client_hook.lua")
		local mod = env.mod
		-- The copy's own caches, as the twin's marker driver has them.
		local caches = {
			_custom_marker_units = { marked = true },
			_last_hit_time = {},
			_last_hit_weakspot = {},
			_last_hit_was_critical = {},
		}

		t.eq(type(hook), "function")
		mod._custom_marker_units.marked = true

		-- time, unit, weak spot, damage, critical: two reports in one gameplay time (the crits OR'd), a
		-- 0-damage report, a later report, one on a unit without a marker, a crit after a plain hit.
		local reports = {
			{ 1, "marked", false, 10, true },
			{ 1, "marked", true, 5, false },
			{ 1, "marked", false, 0, true },
			{ 2, "marked", false, 7, false },
			{ 2, "other", true, 7, true },
			{ 3, "marked", true, 4, false },
			{ 3, "marked", false, 4, true },
			{ 4, "marked", false, 9, false },
		}

		for i = 1, #reports do
			local time, unit, weakspot, damage, critical = unpack(reports[i])

			env.t = time
			hook(nil, nil, unit, "attacker", nil, nil, weakspot, damage, "damaged", "melee", 1, critical)
			copy(caches, unit, weakspot, damage, critical, time)

			for _, name in ipairs({ "_last_hit_time", "_last_hit_weakspot", "_last_hit_was_critical" }) do
				for _, u in ipairs({ "marked", "other" }) do
					t.eq(caches[name][u], mod[name][u], "report " .. i .. ": " .. name .. " of " .. u)
				end
			end
		end

		t.eq(caches._last_hit_was_critical.marked, false)
		t.eq(caches._last_hit_time.marked, 4)
	end },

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
