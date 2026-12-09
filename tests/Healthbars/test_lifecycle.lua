-- Lifecycle: what Healthbars leaves behind when it is disabled or reloaded, the resync after a
-- HUD rebuild, and the registration with the optional Animation Events mod.
--
-- The fakes follow the game's own code: markers are registered and removed like
-- scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:106-227 does, and HUD
-- elements are looked up per HUD like UIHud.element (scripts/managers/ui/ui_hud.lua:271).

local MOD_DIR = "Healthbars/scripts/mods/Healthbars/"
local HB_TYPE = "custom_healthbar"

local function find_hook(env, kind, target, method)
	for i = 1, #env.calls do
		local call = env.calls[i]

		if call.kind == kind and call.args[1] == target and (method == nil or call.args[2] == method) then
			return method == nil and call.args[2] or call.args[3]
		end
	end

	error("no " .. kind .. " for " .. tostring(target) .. "." .. tostring(method))
end

-- A world-marker element with the parts of the vanilla one that Healthbars touches.
local function new_world_markers()
	local element = {
		_markers = {},
		_markers_by_id = {},
		_markers_by_type = {},
		-- Vanilla's own Psykhanium healthbar starts at 0 damage
		-- (world_marker_template_damage_indicator.lua:717).
		_marker_templates = {
			damage_indicator = {
				on_enter = function(widget)
					widget.content.damage_taken = 0
				end,
			},
		},
		_next_id = 1,
	}

	function element:add_marker(marker_type, unit)
		local template = self._marker_templates[marker_type]

		if not template then
			return
		end

		local clone = {}

		for k, v in pairs(template) do
			clone[k] = v
		end

		local marker = {
			id = self._next_id,
			type = marker_type,
			unit = unit,
			template = clone,
			widget = { content = {}, style = {} },
		}

		self._next_id = self._next_id + 1
		self._markers[#self._markers + 1] = marker
		self._markers_by_id[marker.id] = marker
		self._markers_by_type[marker_type] = self._markers_by_type[marker_type] or {}
		self._markers_by_type[marker_type][#self._markers_by_type[marker_type] + 1] = marker

		if clone.on_enter then
			clone.on_enter(marker.widget, marker, clone)
		end
	end

	-- Vanilla runs on_enter, then the callback with the new id (hud_element_world_markers.lua:106-135).
	function element:event_add_world_marker_unit(marker_type, unit, callback)
		local id = self._next_id

		self:add_marker(marker_type, unit)

		if callback and self._markers_by_id[id] then
			callback(id)
		end
	end

	function element:_unregister_marker(marker)
		if marker.template.on_exit then
			marker.template.on_exit(marker.widget, marker, marker.template)
		end

		self._markers_by_id[marker.id] = nil

		for i = 1, #self._markers do
			if self._markers[i].id == marker.id then
				table.remove(self._markers, i)

				break
			end
		end

		local list = self._markers_by_type[marker.type]

		for i = 1, #list do
			if list[i].id == marker.id then
				table.remove(list, i)

				break
			end
		end
	end

	function element:event_remove_world_marker(id)
		local marker = self._markers_by_id[id]

		if marker then
			self:_unregister_marker(marker)
		end
	end

	function element:count(marker_type)
		return #(self._markers_by_type[marker_type or HB_TYPE] or {})
	end

	return element
end

local function new_boss_health()
	local widget = { visible = true, content = { healthbars_indicator_active = true }, style = {} }

	return { _widget_groups = { { healthbars_indicators = widget } }, widget = widget }
end

local function new_hud(elements)
	return {
		element = function(_, name)
			return elements[name]
		end,
	}
end

-- A game with one HUD (optionally a spectator HUD too) and some enemies, shared by every
-- Healthbars instance loaded into it.
local function new_game(options)
	options = options or {}

	local game = {
		world_markers = new_world_markers(),
		boss_health = new_boss_health(),
		units = {},
		mode = options.mode or "coop_complete_objective",
		settings = { renegade_berzerker_enabled = true, renegade_berzerker_show_healthbar = true },
	}

	game.hud = new_hud({ HudElementWorldMarkers = game.world_markers, HudElementBossHealth = game.boss_health })

	if options.spectator then
		game.spectator_world_markers = new_world_markers()
		game.spectator_boss_health = new_boss_health()
		game.spectator_hud = new_hud({
			HudElementWorldMarkers = game.spectator_world_markers,
			HudElementBossHealth = game.spectator_boss_health,
		})
	end

	game.health_alive = {}
	game.alive = {}
	game.unit_to_extension_map = {}

	return game
end

local function add_enemy(game, unit, options)
	options = options or {}
	game.alive[unit] = 1
	game.unit_to_extension_map[unit] = {}

	if options.health_alive ~= false then
		game.health_alive[unit] = true
	end

	game.units[unit] = {
		unit_data_system = {
			breed = function()
				return { name = options.breed or "renegade_berzerker", tags = { minion = true, elite = true } }
			end,
		},
		health_system = {
			total_damage_taken = function()
				return options.damage or 0
			end,
			max_health = function()
				return options.max_health or 1500
			end,
		},
	}
end

-- Loads one Healthbars instance into the game, the way DMF would at startup or after a reload.
local function load_healthbars(t, game, persistent, extra, modules)
	local env = t.Env.new({ settings = game.settings, persistent = persistent, modules = modules })
	local G = env.G

	G.ALIVE = game.alive
	G.HEALTH_ALIVE = game.health_alive
	G.ScriptUnit.has_extension = function(unit, system)
		local extensions = game.units[unit]

		return extensions and extensions[system] or nil
	end
	G.ScriptUnit.extension = function(unit, system)
		return assert(game.units[unit] and game.units[unit][system], "no " .. system)
	end
	G.Managers.ui = {
		get_hud = function()
			return game.hud
		end,
		_spectator_hud = game.spectator_hud,
	}
	G.Managers.state.game_mode = {
		game_mode_name = function()
			return game.mode
		end,
	}
	G.Managers.state.extension = {
		system = function(_, name)
			return name == "health_system" and { _unit_to_extension_map = game.unit_to_extension_map } or nil
		end,
	}

	for name, value in pairs(extra or {}) do
		G[name] = value
	end

	env.mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")
	env:load(MOD_DIR .. "Healthbars.lua")

	-- Markers are added through the event manager, which reaches every world-marker element,
	-- and through Healthbars' hook on event_add_world_marker_unit.
	local add_hook = find_hook(env, "hook", "HudElementWorldMarkers", "event_add_world_marker_unit")

	G.Managers.event = {
		trigger = function(_, event_name, marker_type, unit)
			if event_name == "add_world_marker_unit" then
				for _, element in ipairs({ game.world_markers, game.spectator_world_markers }) do
					add_hook(function(self, type_, unit_)
						self:add_marker(type_, unit_)
					end, element, marker_type, unit)
				end
			end
		end,
	}

	return env
end

-- The HUD's world-marker element is created: Healthbars' init hook runs for it.
local function init_hud(env, game)
	local init_hook = find_hook(env, "hook_safe", "HudElementWorldMarkers", "init")

	init_hook(game.world_markers)

	if game.spectator_world_markers then
		init_hook(game.spectator_world_markers)
	end
end

return {
	{ "the HUD init resyncs one marker per live enabled enemy", function(t)
		local game = new_game()

		add_enemy(game, "rager_1")
		add_enemy(game, "rager_2")

		local env = load_healthbars(t, game, {})

		init_hud(env, game)
		t.eq(game.world_markers:count(), 2)
	end },

	{ "the resync skips an enemy whose health is no longer alive", function(t)
		local game = new_game()

		add_enemy(game, "rager_1")
		add_enemy(game, "dying_rager", { health_alive = false })

		local env = load_healthbars(t, game, {})

		init_hud(env, game)
		t.eq(game.world_markers:count(), 1)
		t.eq(game.world_markers._markers_by_type[HB_TYPE][1].unit, "rager_1")
	end },

	{ "a resynced enemy starts from the damage it already took", function(t)
		local game = new_game()

		add_enemy(game, "hurt_rager", { damage = 500 })

		local env = load_healthbars(t, game, {})

		init_hud(env, game)
		t.eq(game.world_markers._markers_by_type[HB_TYPE][1].widget.content.damage_taken, 500)
	end },

	{ "disabling removes the markers and the template from both HUDs and hides boss indicators", function(t)
		local game = new_game({ spectator = true })

		add_enemy(game, "rager_1")

		local env = load_healthbars(t, game, {})

		init_hud(env, game)
		t.eq(game.world_markers:count(), 1)
		t.eq(game.spectator_world_markers:count(), 1)

		env.mod.on_disabled()

		t.eq(game.world_markers:count(), 0)
		t.eq(game.spectator_world_markers:count(), 0)
		t.eq(game.world_markers._marker_templates[HB_TYPE], nil)
		t.eq(game.spectator_world_markers._marker_templates[HB_TYPE], nil)
		t.eq(game.boss_health.widget.visible, false)
		t.eq(game.spectator_boss_health.widget.visible, false)
		t.eq(next(env.mod._custom_marker_units), nil)
	end },

	{ "unloading for a reload tears down; unloading at game exit doesn't", function(t)
		local game = new_game()

		add_enemy(game, "rager_1")

		local env = load_healthbars(t, game, {})

		init_hud(env, game)
		env.mod.on_unload(true)
		t.eq(game.world_markers:count(), 1)

		env.mod.on_unload(false)
		t.eq(game.world_markers:count(), 0)
	end },

	{ "a reload leaves one marker per enemy, with or without the old instance's teardown", function(t)
		for _, old_instance_tears_down in ipairs({ true, false }) do
			local game = new_game()
			local persistent = {}

			add_enemy(game, "rager_1")
			add_enemy(game, "rager_2")

			local old = load_healthbars(t, game, persistent)

			init_hud(old, game)

			if old_instance_tears_down then
				old.mod.on_unload(false)
			end

			local new = load_healthbars(t, game, persistent)

			new.mod.on_enabled()
			t.eq(game.world_markers:count(), 2, "teardown " .. tostring(old_instance_tears_down))
		end
	end },

	{ "disabling in the Psykhanium gives the enemies their vanilla bars back, at their current damage", function(t)
		local game = new_game({ mode = "shooting_range" })

		add_enemy(game, "rager_1", { damage = 120 })
		add_enemy(game, "rager_2")

		local env = load_healthbars(t, game, {})

		init_hud(env, game)
		t.eq(game.world_markers:count(), 2)
		t.eq(game.world_markers:count("damage_indicator"), 0)

		env.mod.on_disabled()

		t.eq(game.world_markers:count(), 0)
		t.eq(game.world_markers:count("damage_indicator"), 2)

		local damage = {}

		for _, marker in ipairs(game.world_markers._markers_by_type.damage_indicator) do
			damage[marker.unit] = marker.widget.content.damage_taken
		end

		t.eq(damage.rager_1, 120)
		t.eq(damage.rager_2, 0)
	end },

	{ "a reload in the Psykhanium leaves the enemies to the reloaded Healthbars", function(t)
		local game = new_game({ mode = "shooting_range" })

		add_enemy(game, "rager_1")

		local env = load_healthbars(t, game, {})

		init_hud(env, game)
		env.mod.on_unload(false)

		t.eq(game.world_markers:count("damage_indicator"), 0)
	end },

	{ "a resynced marker remembers the damage it started from, for the DPS report", function(t)
		local game = new_game()

		add_enemy(game, "hurt_rager", { damage = 500 })

		local env = load_healthbars(t, game, {})

		init_hud(env, game)
		t.eq(game.world_markers._markers_by_type[HB_TYPE][1].widget.content.damage_taken_at_enter, 500)
	end },

	{ "a destroyed HUD element is forgotten", function(t)
		local game = new_game()
		local env = load_healthbars(t, game, {})

		init_hud(env, game)
		t.eq(env.mod._world_markers, game.world_markers)

		find_hook(env, "hook_safe", "HudElementWorldMarkers", "destroy")(game.world_markers)
		t.eq(env.mod._world_markers, nil)
	end },

	{ "the boss definitions hook tolerates missing tables and fills complete ones", function(t)
		local game = new_game()
		local env = load_healthbars(t, game, {}, {})
		local hook = find_hook(env, "hook_require", "scripts/ui/hud/elements/boss_health/hud_element_boss_health_definitions")

		env.modules["scripts/ui/hud/elements/boss_health/hud_element_boss_health_settings"] = function()
			return { size = { 500, 10 }, size_small = { 228, 10 } }
		end
		env.loaded["scripts/ui/hud/elements/boss_health/hud_element_boss_health_settings"] = nil

		hook({})

		local definitions = {
			single_target_widget_definitions = {},
			left_double_target_widget_definitions = {},
			right_double_target_widget_definitions = {},
		}

		hook(definitions)
		t.ok(definitions.single_target_widget_definitions.healthbars_indicators)
		t.ok(definitions.left_double_target_widget_definitions.healthbars_indicators)
		t.ok(definitions.right_double_target_widget_definitions.healthbars_indicators)
	end },

	{ "a husk health extension is left as the game made it", function(t)
		local game = new_game()
		-- The server class has these methods (scripts/extension_systems/health/health_extension.lua);
		-- the husk class has its own since 1.1 (husk_health_extension.lua:105-126).
		local server_class = {}

		for _, name in ipairs({ "set_last_damaging_unit", "last_damaging_unit", "last_hit_zone_name",
			"last_hit_was_critical", "was_hit_by_critical_hit_this_render_frame" }) do
			server_class[name] = function() end
		end

		local env = load_healthbars(t, game, {}, nil,
			{ ["scripts/extension_systems/health/health_extension"] = server_class })
		local husk = {}

		find_hook(env, "hook_safe", "HuskHealthExtension", "init")(husk, nil, "unit_without_marker")
		t.eq(next(husk), nil)
	end },

	{ "the stagger estimates register once with Animation Events, whatever the load order", function(t)
		for _, animation_events_first in ipairs({ true, false }) do
			local game = new_game()

			game.settings.stagger = true

			-- Shaped like the Animation Events mod's own tables and its initialize() (animation_events.lua:97-136).
			local animation_events = { packs = {}, events = {}, callbacks = {}, all_events = {}, cleared = 0 }

			function animation_events:register_callback(event_name, callback)
				self.callbacks[#self.callbacks + 1] = { event_name = event_name, callback = callback }
			end

			function animation_events:initialize()
				for _, event in pairs(self.events) do
					for event_name, callback in pairs(event) do
						self:register_callback(event_name, callback)
					end
				end
			end

			function animation_events:clear_indices()
				self.cleared = self.cleared + 1
			end

			animation_events.minion_handle_event = function() end
			animation_events.handle_callbacks = function() end

			local env = load_healthbars(t, game, {})

			if animation_events_first then
				env.mods.animation_events = animation_events
			end

			env.mod.on_enabled()

			if not animation_events_first then
				env.mods.animation_events = animation_events
			end

			animation_events:initialize()
			env.mod.on_all_mods_loaded()

			local ours = 0

			for i = 1, #animation_events.callbacks do
				if animation_events.callbacks[i].event_name == "healthbars_stagger" then
					ours = ours + 1
				end
			end

			t.eq(ours, 1, "Animation Events loaded first: " .. tostring(animation_events_first))
			t.eq(#animation_events.packs, 1)
			t.eq(env.mod.animation_events_add_packs, nil)
			t.eq(env.mod.animation_events_add_callbacks, nil)

			env.mod.on_disabled()
			t.eq(#animation_events.callbacks, 0)
			t.eq(#animation_events.packs, 0)
		end
	end },
}
