-- Lifecycle: what Healthbars leaves behind when it is disabled or reloaded, the resync after a
-- HUD rebuild, the registration with the optional Animation Events mod, and Path R's element
-- through the same events (a fresh start, disable and enable, reload).
--
-- The fakes follow the game's own code: markers are registered and removed like
-- scripts/ui/hud/elements/world_markers/hud_element_world_markers.lua:106-227 does, and HUD
-- elements are looked up per HUD like UIHud.element (scripts/managers/ui/ui_hud.lua:271-276). A HUD
-- creates, updates, draws and destroys added elements as UIHud does (ui_hud.lua:249-268, 339-498),
-- and DMF's HUD element registry registers, injects and removes them as
-- dmf/scripts/mods/dmf/modules/gui/custom_hud_elements.lua:40-111, 177-265 does. A HUD is created,
-- rebuilt and destroyed in the game's order (ui_manager.lua:464-477, 506-514): while its
-- world-marker element is created, get_hud() does not return the new HUD.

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

-- A boss health element whose bar 1 widget and on-demand group 4 (Darktide 1.14's bars 3-6, with
-- Healthbars' own marked widget) hold a write. Groups 2 and 3 carry none.
local function new_boss_health()
	local widget = { visible = true, content = { healthbars_indicator_active = true }, style = {} }
	local dynamic = { visible = true, content = { healthbars_indicator_active = true, healthbars_dynamic = true },
		style = {} }

	return {
		_widget_groups = { { healthbars_indicators = widget }, {}, {}, { healthbars_indicators = dynamic } },
		widget = widget,
		dynamic = dynamic,
	}
end

-- A HUD with the fields UIHud.init sets (ui_hud.lua:19-52) that its destroy clears or keeps.
local function new_hud(game, elements, params)
	local hud = {
		_elements = elements,
		_elements_array = {},
		_params = params or { peer_id = "me", local_player_id = 1 },
		_player = { viewport_name = "player1" },
		_ui_renderer = { gui = "hud gui" },
		_element_definitions = {},
	}

	-- As UIHud.element, which errors once UIHud.destroy has cleared _elements (destroy_hud).
	function hud:element(name)
		local elements = self._elements
		local element = elements[name]

		return element
	end

	function hud:player_unit()
		return "player"
	end

	function hud:player_camera()
		return game.camera
	end

	-- UIHud._add_element: validation, then the file (DMF loads it again each time), then the class.
	function hud:add(definition, env)
		local validation_function = definition.validation_function

		if not validation_function or validation_function(self._params) then
			local class = env:load(definition.filename .. ".lua")
			local element = class:new(self, 0, 1)

			self._elements[definition.class_name] = element
			self._elements_array[#self._elements_array + 1] = element
		end
	end

	function hud:update(dt, t)
		for _, element in ipairs(self._elements_array) do
			if element.begin_update then
				element:begin_update(dt, t, game.ui_renderer, game.render_settings)
			end

			element:update(dt, t, game.ui_renderer, game.render_settings)
		end
	end

	function hud:draw(dt, t)
		for _, element in ipairs(self._elements_array) do
			element:draw(dt, t, game.ui_renderer, game.render_settings)
		end
	end

	return hud
end

-- DMF's HUD element registry for one game, shared by every Healthbars instance loaded into it.
-- `log` lists the calls of inject_hud_elements and remove_injected_hud_elements.
local function new_dmf(game)
	local dmf = { elements = {}, log = {}, player_hud = false }

	-- inject_hud_element (custom_hud_elements.lua:90-111).
	local function inject(name)
		local data = dmf.elements[name]
		local hud = dmf.player_hud

		if data.status == "INJECTED" or not data.mod:is_enabled() then
			return
		end

		assert(not hud._elements[name], "element_already_exists")
		hud:add(data.settings, data.env)
		data.status = "INJECTED"
	end

	-- DMFMod:register_hud_element (lines 177-212): a new registration replaces one of the same name.
	function dmf.register(mod, settings, env)
		dmf.elements[settings.class_name] = { mod = mod, settings = settings, env = env, status = "REGISTERED" }

		if dmf.player_hud then
			inject(settings.class_name)
		end

		return true
	end

	-- The hook on UIHud._setup_elements (lines 218-232).
	function dmf.setup_elements(hud)
		dmf.player_hud = hud

		for name in pairs(dmf.elements) do
			inject(name)
		end
	end

	function dmf.inject_hud_elements(mod)
		dmf.log[#dmf.log + 1] = "inject"

		if dmf.player_hud then
			for name, data in pairs(dmf.elements) do
				if data.mod == mod then
					inject(name)
				end
			end
		end
	end

	-- remove_injected_hud_elements (lines 40-86); without a mod, every mod's.
	function dmf.remove_injected_hud_elements(mod)
		dmf.log[#dmf.log + 1] = "remove"

		local hud = dmf.player_hud

		if not hud then
			return
		end

		for name, data in pairs(dmf.elements) do
			if not mod or data.mod == mod then
				local element = hud._elements[name]

				if element and data.status == "INJECTED" then
					for i = #hud._elements_array, 1, -1 do
						if hud._elements_array[i] == element then
							table.remove(hud._elements_array, i)
						end
					end

					hud._elements[name] = nil
					element:destroy(game.ui_renderer)
				end

				data.status = "REGISTERED"
			end
		end
	end

	return dmf
end

-- A game with one HUD (optionally a spectator HUD too) and some enemies, shared by every
-- Healthbars instance loaded into it. The spectator HUD has no world-marker element, as vanilla's
-- has none (scripts/ui/hud/hud_elements_spectator.lua).
local function new_game(options)
	options = options or {}

	local game = {
		world_markers = new_world_markers(),
		boss_health = new_boss_health(),
		units = {},
		mode = options.mode or "coop_complete_objective",
		settings = { renegade_berzerker_enabled = true, renegade_berzerker_show_healthbar = true, show_bar = true },
	}

	game.hud = new_hud(game, { HudElementWorldMarkers = game.world_markers, HudElementBossHealth = game.boss_health })

	if options.spectator then
		game.spectator_boss_health = new_boss_health()
		game.spectator_hud = new_hud(game, { HudElementBossHealth = game.spectator_boss_health },
			{ renderer_name = "spectator_hud_ui_renderer", peer_id = "me", local_player_id = 1 })
	end

	game.health_alive = {}
	game.alive = {}
	game.unit_to_extension_map = {}
	game.damage = {}
	game.positions = {}

	-- What Path R reads: the camera, the renderer and render settings, AttackReportManager's ring
	-- (attack_report_manager.lua:23, 29-60), the queued rays, the event listeners and DMF.
	game.camera = { pos = { 0, 0, 2 } }
	game.ui_renderer = { gui = "hud gui" }
	game.render_settings = { scale = 1, inverse_scale = 1 }

	local ring = {}

	for i = 1, 2048 do
		ring[i] = { attack_type = "melee" }
	end

	game.attack_report = { _ring_buffer = ring, _write_index = 1 }
	game.rays = {}
	game.listeners = {}
	game.dmf = new_dmf(game)
	game.t = 0

	return game
end

local function add_enemy(game, unit, options)
	options = options or {}
	game.alive[unit] = 1
	game.damage[unit] = options.damage or 0
	-- In front of the camera, 8 m away.
	game.n_enemies = (game.n_enemies or 0) + 1
	game.positions[unit] = { (game.n_enemies - 3) * 0.8, 8, 0 }

	if options.health_alive ~= false then
		game.health_alive[unit] = true
	end

	local health_extension = {
		total_damage_taken = function()
			return game.damage[unit]
		end,
		damage_taken = function()
			return game.damage[unit]
		end,
		max_health = function()
			return options.max_health or 1500
		end,
	}

	-- The health system maps each unit to its extension (extension_system_base.lua:109).
	game.unit_to_extension_map[unit] = health_extension
	game.units[unit] = {
		unit_data_system = {
			breed = function()
				return { name = options.breed or "renegade_berzerker", tags = { minion = true, elite = true } }
			end,
		},
		health_system = health_extension,
	}
end

-- Damage with its attack report, as Attack.execute does on the host (attack.lua:391-396).
local function hit(game, unit, damage)
	local manager = game.attack_report
	local index = manager._write_index
	local entry = manager._ring_buffer[index]

	game.damage[unit] = game.damage[unit] + damage
	entry.attacked_unit = unit
	entry.attacking_unit = "teammate"
	entry.attack_type = "melee"
	manager._write_index = index % 2048 + 1
end

-- Loads one Healthbars instance into the game, the way DMF would at startup or after a reload.
local function load_healthbars(t, game, persistent, extra, modules)
	local env = t.Env.new({ settings = game.settings, persistent = persistent, modules = modules })
	local G = env.G

	env.unit_positions = game.positions
	env.mods.DMF = game.dmf
	env.mod.register_hud_element = function(self, settings)
		return game.dmf.register(self, settings, env)
	end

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
		-- GameModeManager's safe raycasts (game_mode_manager.lua:95-118); game_frame answers them.
		create_safe_raycast_object = function()
			return {}
		end,
		add_safe_raycast = function(_, _, _, _, _, cb, e, gen)
			game.rays[#game.rays + 1] = { cb = cb, e = e, gen = gen }
		end,
	}
	G.Managers.state.game_session = {
		is_server = function()
			return true
		end,
		game_session = function()
			return "game_session"
		end,
	}
	G.Managers.state.unit_spawner = {
		game_object_id = function()
			return nil
		end,
	}
	G.Managers.state.attack_report = game.attack_report
	G.Managers.state.extension = {
		system = function(_, name)
			return name == "health_system" and { _unit_to_extension_map = game.unit_to_extension_map } or nil
		end,
	}

	for name, value in pairs(extra or {}) do
		G[name] = value
	end

	-- Markers are added through the event manager, which reaches the world-marker element, and
	-- through Healthbars' hook on event_add_world_marker_unit, found once the mod has loaded.
	-- The event manager is there before: Path R's element registers unit_died when it is created,
	-- which can happen while the mod loads.
	local add_hook

	-- One set of listeners for the game, as the game's one EventManager (event_manager.lua:10-76).
	local listeners = game.listeners

	G.Managers.event = {
		register = function(_, object, event_name, callback_name)
			listeners[event_name] = listeners[event_name] or {}
			listeners[event_name][object] = callback_name
		end,
		unregister = function(_, object, event_name)
			if listeners[event_name] then
				listeners[event_name][object] = nil
			end
		end,
		trigger = function(_, event_name, ...)
			if event_name == "add_world_marker_unit" then
				local marker_type, unit = ...

				add_hook = add_hook or find_hook(env, "hook", "HudElementWorldMarkers", "event_add_world_marker_unit")
				add_hook(function(self, type_, unit_)
					self:add_marker(type_, unit_)
				end, game.world_markers, marker_type, unit)
			end

			for object, callback_name in pairs(listeners[event_name] or {}) do
				object[callback_name](object, ...)
			end
		end,
	}

	env.mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")
	env:load(MOD_DIR .. "Healthbars.lua")

	return env
end

-- How many objects listen to an event.
local function listener_count(game, event_name)
	local n = 0

	for _ in pairs(game.listeners[event_name] or {}) do
		n = n + 1
	end

	return n
end

-- The HUD's world-marker element is created: Healthbars' init hook runs for it. Meanwhile get_hud()
-- returns nil, as UIManager forgets the old HUD as it destroys it and assigns the new one only once
-- it is built (ui_manager.lua:464-477, 506-514).
local function init_hud(env, game)
	local hud = game.hud

	game.hud = nil
	find_hook(env, "hook_safe", "HudElementWorldMarkers", "init")(game.world_markers)
	game.hud = hud
end

-- The player HUD is created: its world-marker element first, then DMF injects the mods' elements
-- after the game's own (custom_hud_elements.lua:218-232), then UIManager says so
-- (ui_manager.lua:464-477).
local function create_hud(env, game)
	init_hud(env, game)
	game.dmf.setup_elements(game.hud)
	env.G.Managers.event:trigger("event_player_hud_created")
end

-- UIHud.destroy (ui_hud.lua:482-511). DMF's hook on it first removes the mods' elements from the
-- player HUD and forgets that HUD, whichever HUD is destroyed (custom_hud_elements.lua:234-239).
-- Then every element is destroyed, which marks it (hud_element_base.lua:276) before Healthbars'
-- destroy hook runs, and the HUD drops its element tables and renderer but stays an object, which a
-- UIManager that was not told can still hand out.
local function destroy_hud(env, game, hud)
	game.dmf.remove_injected_hud_elements()
	game.dmf.player_hud = false

	for name, element in pairs(hud._elements) do
		element.destroyed = true
		find_hook(env, "hook_safe", name, "destroy")(element)
	end

	-- UIHud.destroy's own clean-up (ui_hud.lua:500-506); _player and _params survive.
	hud._elements, hud._elements_array, hud._ui_renderer, hud._element_definitions = nil, nil, nil, nil
end

-- A new player HUD, built as UIManager.create_player_hud builds one (ui_manager.lua:464-477): its
-- world-marker element is created (Healthbars' init hook runs), DMF injects the mods' elements
-- after the game's own, and only then is the HUD assigned and the event triggered. Until then
-- get_hud() returns `during_init`. Returns the init hook's pcall results: DMF's hook_safe would log
-- the error and go on, so the build goes on here too.
local function build_hud(env, game, during_init)
	local world_markers, boss_health = new_world_markers(), new_boss_health()
	local hud = new_hud(game, { HudElementWorldMarkers = world_markers, HudElementBossHealth = boss_health })

	game.hud = during_init

	local ok, err = pcall(find_hook(env, "hook_safe", "HudElementWorldMarkers", "init"), world_markers)

	game.dmf.setup_elements(hud)
	game.hud, game.world_markers, game.boss_health = hud, world_markers, boss_health
	env.G.Managers.event:trigger("event_player_hud_created")

	return ok, err
end

-- Path R's element in the player HUD, if there is one.
local function r_element(game)
	return game.hud._elements.HudElementHealthbarsOverhead
end

-- One frame: the rays queued before it are answered (nothing blocks them), then the HUD updates and
-- draws.
local function game_frame(game, dt)
	dt = dt or 1 / 60
	game.t = game.t + dt

	local rays = game.rays

	game.rays = {}

	for _, ray in ipairs(rays) do
		ray.cb(0, { ray.e, ray.gen }, nil)
	end

	game.hud:update(dt, game.t)
	game.hud:draw(dt, game.t)
end

-- A Healthbars instance, enabled as DMF enables a mod right after loading it
-- (dmf_mod_manager.lua:133-135; toggling.lua:10-17).
local function load_r(t, game, persistent)
	local env = load_healthbars(t, game, persistent or {})

	env.mod.on_enabled()

	return env
end

-- A player HUD rebuilt in the Psykhanium. While UIHud.init creates the new world-marker element,
-- UIManager has not assigned the new HUD yet (ui_manager.lua:474), so get_hud() returns:
--   "nil"       vanilla's rebuild, which forgets the old HUD as it destroys it
--               (ui_manager.lua:506-514);
--   "destroyed" the old HUD, destroyed: mods that rebuild the HUD themselves (Flux; NumericUI up to
--               27e429e) call its destroy and create_player_hud without clearing it;
--   "live"      in theory, an older HUD that is still live.
-- Healthbars' init hook raises no error, tracks the new element, and its resync hands the vanilla
-- bar of an enemy whose breed has its bars off to that element.
local function rebuild_case(during_init)
	return function(t)
		local game = new_game({ mode = "shooting_range" })

		game.settings.chaos_hound_enabled = false
		add_enemy(game, "rager_1")
		add_enemy(game, "hound_1", { breed = "chaos_hound" })

		local env = load_r(t, game)
		local runtime = env.mod._hb_runtime

		create_hud(env, game)

		local old_hud, old_markers = game.hud, game.world_markers

		t.eq(env.mod._world_markers, old_markers)
		t.eq(old_markers:count("damage_indicator"), 1, "the first HUD's resync gave the hound its vanilla bar")

		if during_init ~= "live" then
			destroy_hud(env, game, old_hud)
			t.eq(env.mod._world_markers, nil, "the destroyed element is forgotten")
			t.eq(runtime.attached, false, "Path R's element went with the HUD")
		end

		if during_init == "destroyed" then
			t.raises(function()
				old_hud:element("HudElementWorldMarkers")
			end, "attempt to index local 'elements' (a nil value)", "the destroyed HUD errors as vanilla's does")
		end

		local ok, err = build_hud(env, game, during_init ~= "nil" and old_hud or nil)
		local new_markers = game.world_markers

		t.ok(ok, "the init hook raised " .. tostring(err))
		t.eq(env.mod._world_markers, new_markers, "the new element is tracked")
		t.eq(new_markers:count("damage_indicator"), 1, "the new element got the hound's vanilla bar")
		t.eq(new_markers._markers_by_type.damage_indicator[1].unit, "hound_1")
		t.eq(old_markers:count("damage_indicator"), 1, "the old element got nothing")

		-- A live old HUD keeps Path R's element, which DMF then does not inject again
		-- (custom_hud_elements.lua:90-97).
		if during_init ~= "live" then
			t.eq(runtime.attached, r_element(game), "Path R's element of the new HUD attached")
			t.eq(runtime.has("rager_1"), true)
		end
	end
end

-- A destroyed HUD that UIManager still hands out, as get_hud() ("player") or as _spectator_hud
-- ("spectator"), is no HUD to the lookups through current_world_markers and hud_elements; the live
-- HUD beside it is still found. Each caller is called in the Psykhanium, where teardown_r looks the
-- world-marker element up too.
local function destroyed_hud_case(which)
	return function(t)
		local game = new_game({ mode = "shooting_range", spectator = true })

		game.settings.show_vanilla_boss_bar_indicators = false
		add_enemy(game, "rager_1")

		local env = load_r(t, game)

		create_hud(env, game)

		local live_boss = which == "player" and game.spectator_boss_health or game.boss_health

		destroy_hud(env, game, which == "player" and game.hud or game.spectator_hud)

		local raised = {}

		for _, call in ipairs({
			{ "on_setting_changed (hide_existing_boss_indicators)", function()
				env.mod.on_setting_changed("show_vanilla_boss_bar_indicators")
			end },
			-- DMF: the hooks go, the element is removed, then on_disabled (toggling.lua:19-21).
			{ "on_disabled (teardown_r, then hide_existing_boss_indicators)", function()
				env.mod._enabled = false
				game.dmf.remove_injected_hud_elements(env.mod)
				env.mod.on_disabled()
			end },
			{ "on_enabled (current_world_markers, then the resync)", function()
				env.mod._enabled = true
				game.dmf.inject_hud_elements(env.mod)
				env.mod.on_enabled()
			end },
		}) do
			local ok, err = pcall(call[2])

			if not ok then
				raised[#raised + 1] = call[1] .. ": " .. tostring(err)
			end
		end

		t.eq(table.concat(raised, "; "), "", "the callers' errors")
		t.eq(live_boss.widget.visible, false, "the live HUD's boss indicators are hidden")
		t.eq(live_boss.dynamic.visible, false)
		t.eq(env.mod._world_markers, which == "spectator" and game.world_markers or nil,
			"on_enabled tracks the live player HUD's element only")
	end
end

return {
	-- The element's attach scans the health system for live enemies itself (HealthbarsRuntime.lua's
	-- scan), and the records take no unit whose health is gone (HealthbarsRecords.lua, Records.spawn).
	-- In the Psykhanium the resync and the teardown also hand out vanilla bars, so their own filter
	-- (visit_live_health_units) keeps a dying enemy from getting one.
	{ "the resync and the teardown skip an enemy whose health is no longer alive", function(t)
		local game = new_game({ mode = "shooting_range" })

		-- A breed with its bars off: the Psykhanium's resync gives its enemies their vanilla bars.
		game.settings.chaos_hound_enabled = false
		add_enemy(game, "rager_1")
		add_enemy(game, "dying_rager", { health_alive = false })
		add_enemy(game, "dying_hound", { breed = "chaos_hound", health_alive = false })

		local env = load_r(t, game)
		local runtime = env.mod._hb_runtime

		create_hud(env, game)
		t.eq(runtime.has("rager_1"), true)
		t.eq(runtime.has("dying_rager"), false, "the attach's scan")

		-- A resync: the mod enabled again.
		env.mod.on_enabled()
		t.eq(runtime.has("rager_1"), true)
		t.eq(runtime.has("dying_rager"), false, "the resync")
		t.eq(game.world_markers:count("damage_indicator"), 0, "the resync gave the dying hound no vanilla bar")

		-- The teardown gives the enemies Healthbars drew their vanilla bars back.
		env.mod._enabled = false
		game.dmf.remove_injected_hud_elements(env.mod)
		env.mod.on_disabled()
		t.eq(game.world_markers:count("damage_indicator"), 1, "the teardown gave the dying rager no vanilla bar")
		t.eq(game.world_markers._markers_by_type.damage_indicator[1].unit, "rager_1")
	end },

	{ "a reload hides a boss element that showed indicators and then went inactive", function(t)
		local game = new_game()
		local env = load_healthbars(t, game, {})
		local update = find_hook(env, "hook_safe", "HudElementBossHealth", "update")
		-- An element no HUD hands out (nor the spectator HUD): only the tracked reference reaches it.
		-- Its widget holds a write (new_boss_health).
		local stray = new_boss_health()

		stray._is_active, stray._active_targets_array = true, {}
		update(stray, 1 / 60)
		t.eq(env.mod._boss_health_element, stray)

		-- Its last target ended, and the HUD's own element has no boss: both inactive
		-- (hud_element_boss_health.lua:37, 212-213), and updated on.
		stray._is_active = false
		game.boss_health._is_active = false

		for _ = 1, 3 do
			update(stray, 1 / 60)
			update(game.boss_health, 1 / 60)
		end

		t.eq(env.mod._boss_health_element, stray, "an inactive element does not replace the tracked one")
		t.eq(stray.widget.visible, true, "an inactive element's widget is left as it is")
		t.eq(stray.dynamic.visible, true, "an inactive element's on-demand widget is left as it is")

		env.mod.on_unload(false)
		t.eq(stray.widget.visible, false, "hidden by the reload's teardown")
		t.eq(stray.widget.content.healthbars_indicator_active, false)
		t.eq(stray.dynamic.visible, false, "the on-demand widget hidden by the reload's teardown")
		t.eq(stray.dynamic.content.healthbars_indicator_active, false)
		t.eq(game.boss_health.widget.visible, false)
		t.eq(game.boss_health.dynamic.visible, false)
		t.eq(env.mod._boss_health_element, nil)
	end },

	-- 26.10.24 has no on_unload, so a hot reload right after updating from it finds its markers still in
	-- the world-marker element, each with its own copy of that version's template
	-- (hud_element_world_markers.lua:106-135). They stay there beside Path R's bars until the next HUD;
	-- restarting the game once after updating avoids them.
	{ "a reload over 26.10.24's leftover marker leaves it there and gives each enemy one Path R entry", function(t)
		local game = new_game()

		add_enemy(game, "rager_1")
		add_enemy(game, "rager_2")

		-- The mission's HUD exists, with a stand-in for 26.10.24's template and the marker it left.
		game.dmf.setup_elements(game.hud)
		game.world_markers._marker_templates[HB_TYPE] = { name = HB_TYPE }
		game.world_markers:add_marker(HB_TYPE, "rager_1")

		local env = load_r(t, game)
		local runtime = env.mod._hb_runtime

		t.ok(r_element(game), "DMF injected the element into the HUD")
		t.eq(runtime.attached, r_element(game))
		t.eq(runtime.has("rager_1"), true)
		t.eq(runtime.has("rager_2"), true)
		t.eq(runtime.records.n_recs + runtime.records.n_cands, 2, "one entry per enemy")
		t.eq(game.world_markers:count(), 1, "the leftover marker is still there")
		t.eq(game.world_markers._markers_by_type[HB_TYPE][1].unit, "rager_1")
		t.ok(game.world_markers._marker_templates[HB_TYPE], "and its template")
	end },

	{ "a destroyed HUD element is forgotten", function(t)
		local game = new_game()
		local env = load_healthbars(t, game, {})

		init_hud(env, game)
		t.eq(env.mod._world_markers, game.world_markers)

		find_hook(env, "hook_safe", "HudElementWorldMarkers", "destroy")(game.world_markers)
		t.eq(env.mod._world_markers, nil)
	end },

	{ "a HUD rebuilt while get_hud() returns nil (vanilla): the init hook tracks the new element and hands it the vanilla bars", rebuild_case("nil") },
	{ "a HUD rebuilt while get_hud() returns the destroyed HUD (a mod's rebuild): the init hook raises no error, tracks the new element and hands it the vanilla bars", rebuild_case("destroyed") },
	{ "a HUD built while get_hud() returns an older live HUD: the init hook tracks the new element, not the older one, and hands it the vanilla bars", rebuild_case("live") },
	{ "a destroyed player HUD that get_hud() still returns is skipped by on_enabled, the teardown and the boss indicators' hiding", destroyed_hud_case("player") },
	{ "a destroyed spectator HUD still in _spectator_hud is skipped by the teardown and the boss indicators' hiding", destroyed_hud_case("spectator") },

	-- The resync's own lookup is a fallback: the init hook and on_enabled track an element before
	-- they call it. In the game nothing is tracked only while no HUD has the element; the test
	-- forgets the tracked one to reach the lookup from on_setting_changed.
	{ "a resync with no world-marker element tracked looks up the HUD's and hands it the vanilla bars", function(t)
		local game = new_game({ mode = "shooting_range" })

		game.settings.chaos_hound_enabled = false
		add_enemy(game, "rager_1")
		add_enemy(game, "hound_1", { breed = "chaos_hound" })

		local env = load_r(t, game)

		create_hud(env, game)
		t.eq(game.world_markers:count("damage_indicator"), 1, "the hound's vanilla bar")
		game.world_markers:event_remove_world_marker(game.world_markers._markers_by_type.damage_indicator[1].id)
		env.mod._world_markers = nil

		env.mod.on_setting_changed("chaos_hound_enabled")
		t.eq(env.mod._world_markers, game.world_markers, "the resync looked the element up")
		t.eq(game.world_markers:count("damage_indicator"), 1, "and gave the hound its vanilla bar again")
		t.eq(game.world_markers._markers_by_type.damage_indicator[1].unit, "hound_1")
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

	{ "the stagger estimates stay with Animation Events while the setting is on; the setting takes them and what they recorded", function(t)
		local game = new_game()

		game.settings.stagger = true

		local animation_events = { packs = {}, events = {}, callbacks = {}, all_events = {} }

		function animation_events:register_callback(event_name, callback)
			self.callbacks[#self.callbacks + 1] = { event_name = event_name, callback = callback }
		end

		function animation_events:clear_indices() end

		animation_events.minion_handle_event = function() end
		animation_events.handle_callbacks = function() end

		local env = load_healthbars(t, game, {})

		env.mods.animation_events = animation_events
		env.mod.on_enabled()
		t.eq(#animation_events.packs, 1, "registered")

		local callbacks = #animation_events.callbacks

		t.ok(callbacks > 0)

		-- The estimate's start, as Animation Events calls it for a minion's stagger animation.
		local function start(unit)
			for i = 1, #animation_events.callbacks do
				local entry = animation_events.callbacks[i]

				if entry.event_name == "healthbars_stagger" then
					entry.callback("an_animation", 1, unit, false, "minion")
				end
			end
		end

		start("staggered_unit")
		t.ok(env.mod._estimated_stagger_start_times.staggered_unit ~= nil, "Path R's states get the estimate")

		-- The setting takes them away, and what the hooks and the estimates recorded.
		env.mod._stagger_end_times.some_unit = 12
		game.settings.stagger = false
		env.mod.on_setting_changed("stagger")
		t.eq(#animation_events.packs, 0, "gone with the setting")
		t.eq(#animation_events.callbacks, 0)
		t.eq(env.mod._stagger_end_times.some_unit, nil, "what the hooks recorded goes")
		t.eq(env.mod._estimated_stagger_start_times.staggered_unit, nil, "and what the estimates recorded")
		start("other_unit")
		t.eq(env.mod._estimated_stagger_start_times.other_unit, nil)
	end },

	-- -------------------------------------------------------------------------------------------
	-- Path R
	-- -------------------------------------------------------------------------------------------

	{ "Path R from a fresh start: on_enabled listens for the HUD, the first mission's HUD attaches", function(t)
		local game = new_game()
		local persistent = {}
		local hud = game.hud

		add_enemy(game, "rager_1")
		add_enemy(game, "rager_2")

		-- DMF loads the mod and enables it right away (dmf_mod_manager.lua:133-135; toggling.lua:10-17),
		-- before any HUD or game state's extension manager exists.
		game.hud = nil

		local env = load_healthbars(t, game, persistent)
		local G = env.G
		local extension_manager = G.Managers.state.extension

		G.Managers.state.extension = nil
		env.mod.on_enabled(true)

		local runtime = env.mod._hb_runtime

		t.eq(runtime.listening, true, "the HUD-created check is registered")
		t.eq(listener_count(game, "event_player_hud_created"), 1)
		t.eq(runtime.attached, false)
		t.eq(runtime.has("rager_1"), false, "the resync found no extension manager")
		t.eq(env.mod._world_markers, nil, "no world-marker element to track")

		-- The first mission's HUD: the world-marker element's init hook, then DMF injects the element,
		-- which attaches and scans the enemies, then UIManager's event.
		game.hud = hud
		G.Managers.state.extension = extension_manager
		create_hud(env, game)

		local element = r_element(game)

		t.ok(element, "the element was created")
		t.eq(runtime.attached, element)
		t.eq(runtime.has("rager_1"), true, "the attach scanned the enemies")
		t.eq(runtime.has("rager_2"), true)
		t.eq(runtime.hud_warned, false)
		t.eq(#env:calls_of("warning"), 0)
		t.eq(game.world_markers:count(), 0, "no marker")
		t.eq(game.world_markers._marker_templates[HB_TYPE], nil, "no template")

		-- And it draws: the hit enemy's bar after its first ray.
		game_frame(game)
		hit(game, "rager_1", 100)

		for _ = 1, 4 do
			game_frame(game)
		end

		t.eq(runtime.n_drawn, 1)
	end },

	{ "Path R: the HUD's element tracks the live enemies and the init hook the new ones; no marker is added", function(t)
		local game = new_game()

		-- A second breed with Healthbars, for the init hook's enemy.
		game.settings.chaos_hound_enabled = true
		add_enemy(game, "rager_1")
		add_enemy(game, "rager_2")

		local env = load_r(t, game)

		create_hud(env, game)

		local runtime = env.mod._hb_runtime
		local element = r_element(game)

		t.ok(element, "the element was created")
		t.eq(runtime.attached, element)
		t.eq(runtime.has("rager_1"), true)
		t.eq(runtime.has("rager_2"), true)
		t.eq(game.world_markers:count(), 0)
		t.eq(game.world_markers._marker_templates[HB_TYPE], nil, "no template")
		t.eq(env.mod._world_markers, game.world_markers, "the world-marker element is tracked")

		-- A new enemy: the health extension's init hook.
		add_enemy(game, "rager_3", { breed = "chaos_hound" })
		find_hook(env, "hook_safe", "HealthExtension", "init")(game.units.rager_3.health_system, nil, "rager_3")
		t.eq(runtime.has("rager_3"), true)
		t.eq(game.world_markers:count(), 0)

		-- Every entry keeps its unit's breed (features_of gives it with the features): from the scan,
		-- the init hook and the resync's ensure.
		local by_unit = runtime.records.by_unit

		t.eq(by_unit.rager_1.breed.name, "renegade_berzerker", "the scan")
		t.eq(by_unit.rager_3.breed.name, "chaos_hound", "the init hook")
		runtime.drop("rager_2")
		t.eq(runtime.has("rager_2"), false)
		t.eq(runtime.ensure("rager_2"), true)
		t.eq(by_unit.rager_2.breed.name, "renegade_berzerker", "the resync")

		-- A marker of the world markers' old type passes to the element as any other type does: with
		-- a template registered for it (a stand-in here), the element adds it.
		game.world_markers._marker_templates[HB_TYPE] = { name = HB_TYPE }
		env.G.Managers.event:trigger("add_world_marker_unit", HB_TYPE, "rager_1")
		t.eq(game.world_markers:count(), 1, "the element added it")

		-- The bars of hit enemies are drawn after their first ray. The first frames read the health the
		-- enemies start from.
		game_frame(game)
		hit(game, "rager_1", 100)
		hit(game, "rager_2", 100)

		for _ = 1, 4 do
			game_frame(game)
		end

		t.eq(runtime.n_drawn, 2)
		t.ok((env.engine_calls["Gui2.bitmap"] or 0) >= 2, "end caps were drawn")
	end },

	{ "Path R: Fade healthbars behind other enemies, turned on, moved and off on the options page, reaches the healthbars of the whole mod (#192)", function(t)
		local game = new_game()

		add_enemy(game, "front")
		add_enemy(game, "back")
		game.positions.front, game.positions.back = { 0, 5, 0 }, { 0, 10, 0 }

		local env = load_r(t, game)
		local system = env.G.Managers.state.extension.system
		local side = {
			relation_units = function(_, relation)
				return relation == "enemy" and { "front", "back" } or nil
			end,
		}
		local side_system = {
			get_side_from_name = function(_, name)
				return name == "heroes" and side or nil
			end,
		}

		env.G.Managers.state.extension.system = function(self, name)
			return name == "side_system" and side_system or system(self, name)
		end

		create_hud(env, game)

		local e = env.mod._hb_runtime.records.by_unit.back

		-- The strength left after a second of frames.
		local function strength()
			hit(game, "back", 1)

			for _ = 1, 60 do
				game_frame(game)
			end

			t.ok(e.los * e.vis > 0, "the healthbar is up")

			return e.alpha / (e.los * e.vis)
		end

		local function save(setting_id, value)
			game.settings[setting_id] = value
			env.mod.on_setting_changed(setting_id)
		end

		game_frame(game)
		t.eq(strength(), 1, "off by default")
		save("fade_covered_healthbars", true)
		t.near(strength(), 0.4, 1e-12, "on: 40 % without a saved opacity")
		save("covered_healthbar_opacity", 75)
		game_frame(game)
		t.near(e.alpha / (e.los * e.vis), 0.75, 1e-12, "another opacity, in the next frame")
		save("fade_covered_healthbars", false)
		game_frame(game)
		t.eq(e.alpha, e.los * e.vis, "off")
	end },

	{ "Path R: the texts' settings through the whole mod: a drag, the page's reset, a change while the mod is off, a silent one, a new HUD, a reload (increment 18b)", function(t)
		local game = new_game({ mode = "shooting_range" })
		local persistent = {}

		add_enemy(game, "rager_1", { max_health = 1e6 })
		-- A hit without an owner: a white number.
		game.unit_to_extension_map.rager_1.last_damaging_unit = function() end

		for id, value in pairs({ show_damage_numbers = true, show_dps = true, show_armour_type = false, post_kill_display_duration = 0,
			renegade_berzerker_show_damage_numbers = true, renegade_berzerker_show_dps = true }) do
			game.settings[id] = value
		end

		-- The texts drawn, from whichever instance of the mod.
		local drawn = {}
		local Gui2 = {
			rect = function() end,
			bitmap = function() end,
			slug_text = function(_, text, _, font_size, _, _, options)
				if type(text) == "number" then
					drawn[#drawn + 1] = { size = font_size, alpha = options.color[1], green = options.color[3] }
				end
			end,
		}

		local function started()
			local env = load_healthbars(t, game, persistent, { Gui2 = Gui2 })

			env.mod.on_enabled()

			return env
		end

		local env = started()

		-- The newest number in the next frame, 1 s after its hit: its size as a share of today's (14.4 x 1.2 from 100 on),
		-- its opacity and the green of its colour.
		local function number()
			hit(game, "rager_1", 500)

			for _ = 1, 60 do
				game_frame(game)
			end

			drawn = {}
			game_frame(game)
			t.ok(#drawn >= 1, "a number is drawn")

			return drawn[1].size / (14.4 * 1.2), drawn[1].alpha, drawn[1].green
		end

		local function check(where, size, alpha, green)
			local s, a, g = number()

			t.near(s, size, 1e-9, where .. ": size")
			t.near(a, alpha, 1e-9, where .. ": opacity")
			t.near(g, green, 1e-9, where .. ": green")
		end

		local function change(setting_id, value)
			game.settings[setting_id] = value
			env.mod.on_setting_changed(setting_id)
		end

		create_hud(env, game)
		game_frame(game)
		check("nothing saved", 1, 255, 255)

		-- A drag of the slider and of the picker: each step shows in the next frame, on the numbers that are there.
		for step = 1, 20 do
			change("damage_number_normal_size", 100 + 5 * step)
			change("damage_number_normal_color", { 255 - 10 * step, 255, 200 - step, 0 })
			drawn = {}
			game_frame(game)
			t.near(drawn[1].size, 14.4 * 1.2 * (1 + 0.05 * step), 1e-9, "step " .. step)
			t.near(drawn[1].alpha, 255 - 10 * step, 1e-9)
			t.near(drawn[1].green, 200 - step, 1e-9)
		end

		check("after the drag", 2, 55, 180)

		-- The page's reset: DMF writes each default with its notification, in any order, then calls on_settings_reset.
		for id, value in pairs({ damage_number_normal_size = 100, damage_number_normal_color = { 255, 255, 255, 255 },
			damage_number_limit = "all", damage_number_animation = "full" }) do
			change(id, value)
		end

		env.mod.on_settings_reset()
		check("reset", 1, 255, 255)

		-- Without a notification: at the next reset's end, at the next game state, or at the next HUD.
		game.settings.damage_number_normal_size = 50
		check("not told", 1, 255, 255)
		env.mod.on_settings_reset()
		check("told by a reset", 0.5, 255, 255)
		game.settings.damage_number_normal_size = 75
		env.mod.on_game_state_changed("enter", "StateGameplay")
		check("told by a game state", 0.75, 255, 255)

		-- The mod is off while the player changes them: nothing raises, and they hold once it is on again.
		env.mod._enabled = false
		game.dmf.remove_injected_hud_elements(env.mod)
		env.mod.on_disabled()
		change("damage_number_normal_size", 160)
		change("damage_number_normal_color", { 80, 1, 2, 3 })
		change("damage_number_limit", 1)
		drawn = {}
		hit(game, "rager_1", 500)
		game_frame(game)
		t.eq(#drawn, 0, "off")
		env.mod._enabled = true
		game.dmf.inject_hud_elements(env.mod)
		env.mod.on_enabled()
		check("on again", 1.6, 80, 2)

		-- A limit of 1 that came while it was off.
		hit(game, "rager_1", 300)
		game_frame(game)
		drawn = {}
		game_frame(game)
		t.eq(#drawn, 1, "the limit")

		-- A new HUD, with a value nobody told of.
		destroy_hud(env, game, game.hud)
		game.settings.damage_number_normal_size = 120
		build_hud(env, game, nil)
		game_frame(game)
		check("a new HUD", 1.2, 80, 2)

		-- A reload: the new instance reads them itself.
		game.dmf.remove_injected_hud_elements()
		env.mod.on_unload(false)
		game.settings.damage_number_normal_color = { 33, 1, 7, 3 }
		env = started()
		game_frame(game)
		check("a reload", 1.2, 33, 7)

		-- Opacity 0 for all three kinds, live: the numbers that are there go too.
		for _, kind in ipairs({ "normal", "weakspot", "critical" }) do
			change("damage_number_" .. kind .. "_color", { 0, 255, 255, 255 })
		end

		drawn = {}
		game_frame(game)
		hit(game, "rager_1", 500)
		game_frame(game)
		t.eq(#drawn, 0, "opacity 0")
	end },

	-- The status indicators of Path R (R3) take full debug from the settings snapshot
	-- (HealthbarsRecords.lua's read_settings), the status engine from the live flag
	-- (HealthbarsCore.lua's refresh_boss_status). So every path of Healthbars.lua that can give
	-- mod._psykhanium_full_debug_display a new value while Path R runs refreshes the snapshot. The
	-- same scan finds nothing of the world-marker renderer left in Healthbars.lua.
	{ "Path R: every path that moves the Psykhanium's full-debug flag refreshes the settings snapshot; no world-marker renderer is left", function(t)
		-- The calls that read the flag's inputs, by the function they are in. Only those marked
		-- "refreshes" run while the records run; each of them is exercised below. The others:
		-- should_enable_marker reads them only when given no behaviour, which no caller does;
		-- teardown_r runs once the runtime is detached (its next attach refreshes); the main chunk
		-- runs before any attach; and the world-marker element's add_world_marker_unit hook, which
		-- reads inputs that only change through a path below.
		local EXPECTED = {
			"should_enable_marker", "resync_existing_healthbars refreshes", "teardown_r", "main chunk",
			"mod.on_setting_changed refreshes", "mod.on_enabled refreshes", "HudElementWorldMarkers init refreshes",
			"HudElementWorldMarkers event_add_world_marker_unit",
		}
		local file = assert(io.open(t.root .. MOD_DIR .. "Healthbars.lua", "rb"))
		local text = file:read("*a"):gsub("\r\n", "\n")

		file:close()

		-- No renderer switch, no attack-report hook and no marker type of Healthbars' own. The field
		-- _renderer is looked for after a dot or in quotes, as Healthbars.lua also names ui_renderer.
		for _, name in ipairs({ "._renderer", '"_renderer"', "dev_set_renderer", "add_attack_result", "custom_healthbar" }) do
			t.ok(not text:find(name, 1, true), "Healthbars.lua names " .. name)
		end

		local found = {}
		local where = "main chunk"
		local seen_in = {}

		for line in text:gmatch("([^\n]*)\n") do
			local name = line:match("^local function ([%w_]+)") or line:match("^function ([%w_.]+)") or
				line:match("^([%w_.]+) = function")
			local target, method = line:match('^mod:hook[%w_]*%("([%w_]+)", "([%w_]+)"')

			if name then
				where = name
			elseif target then
				where = target .. " " .. method
			elseif line:match("^end") then
				-- Back in the main chunk after a top-level function or hook.
				where = "main chunk"
			end

			if line:find("current_psykhanium_behavior()", 1, true) and not line:find("local function", 1, true) then
				local key = where

				if seen_in[where] then
					key = where .. " (again)"
				end

				seen_in[where] = true
				found[#found + 1] = key
			end
		end

		local expected_places = {}

		for i = 1, #EXPECTED do
			expected_places[i] = EXPECTED[i]:gsub(" refreshes$", "")
		end

		t.same(found, expected_places, "the calls of current_psykhanium_behavior")

		-- Each refreshing path, in the Psykhanium, with the flag moving both ways.
		local game = new_game({ mode = "shooting_range" })

		add_enemy(game, "rager_1")
		game.settings.psykhanium_healthbar_behavior = "normal"

		local env = load_r(t, game)

		create_hud(env, game)

		local runtime = env.mod._hb_runtime
		local cfg = runtime.cfg
		local full = false

		local function check(path)
			t.eq(env.mod._psykhanium_full_debug_display, full, path .. ": the flag")
			t.eq(cfg.full_debug, full, path .. ": the snapshot")
		end

		local function flip()
			full = not full
			game.settings.psykhanium_healthbar_behavior = full and "full_debug" or "normal"
		end

		check("attach")

		-- A setting changed (DMF's notification).
		flip()
		env.mod.on_setting_changed("psykhanium_healthbar_behavior")
		check("on_setting_changed")

		-- A new HUD: the world-marker element's init hook (the resync), then Path R's attach.
		flip()
		init_hud(env, game)
		check("the world markers' init")

		-- A game state change, a settings reset, the mod enabled again.
		flip()
		env.mod.on_game_state_changed()
		check("on_game_state_changed")
		flip()
		env.mod.on_settings_reset()
		check("on_settings_reset")
		flip()
		env.mod._enabled = false
		game.dmf.remove_injected_hud_elements(env.mod)
		env.mod.on_disabled()
		env.mod._enabled = true
		game.dmf.inject_hud_elements(env.mod)
		env.mod.on_enabled()
		check("on_enabled")

		-- Leaving the Psykhanium: a new HUD in a mission.
		game.mode = "coop_complete_objective"
		full = false
		init_hud(env, game)
		check("a mission's HUD")

		-- A setting that needs no resync: only on_setting_changed's own refresh takes it.
		game.settings.show_bar = not cfg.show_bar
		env.mod.on_setting_changed("show_bar")
		t.eq(cfg.show_bar, game.settings.show_bar, "on_setting_changed without a resync")
	end },

	-- The boss bars are not Path R's, but the same disable hides their indicators on every HUD.
	{ "Path R: disabling detaches the element and hides the boss indicators on both HUDs, the on-demand ones too", function(t)
		local game = new_game({ spectator = true })

		add_enemy(game, "rager_1")

		local env = load_r(t, game)
		local runtime = env.mod._hb_runtime

		create_hud(env, game)
		t.eq(runtime.attached, r_element(game))
		t.eq(runtime.has("rager_1"), true)

		-- DMF: the hooks go, the element is removed, then on_disabled (toggling.lua:19-21).
		env.mod._enabled = false
		game.dmf.remove_injected_hud_elements(env.mod)
		env.mod.on_disabled()

		t.eq(runtime.attached, false)
		t.eq(r_element(game), nil)
		t.eq(listener_count(game, "event_player_hud_created"), 0)
		t.eq(game.boss_health.widget.visible, false)
		t.eq(game.spectator_boss_health.widget.visible, false)
		t.eq(game.boss_health.dynamic.visible, false, "the on-demand bar's widget")
		t.eq(game.boss_health.dynamic.content.healthbars_indicator_active, false)
		t.eq(game.spectator_boss_health.dynamic.visible, false, "the spectator HUD's on-demand bar's widget")
	end },

	{ "Path R: disabling in the Psykhanium gives the vanilla bars back, enabling takes them again and refuses new ones", function(t)
		local game = new_game({ mode = "shooting_range" })

		add_enemy(game, "rager_1", { damage = 120 })
		add_enemy(game, "rager_2")
		add_enemy(game, "gunner", { breed = "renegade_gunner" })

		-- The range gave every enemy its vanilla bar before Healthbars came.
		for _, unit in ipairs({ "rager_1", "rager_2", "gunner" }) do
			game.world_markers:add_marker("damage_indicator", unit)
		end

		local env = load_r(t, game)

		create_hud(env, game)

		local runtime = env.mod._hb_runtime

		t.eq(game.world_markers:count("damage_indicator"), 1, "only the gunner, a breed without Healthbars, keeps it")
		t.eq(runtime.has("rager_1"), true)
		t.eq(runtime.has("gunner"), false)

		-- DMF: the hooks go, the element is removed, then on_disabled (toggling.lua:19-21).
		env.mod._enabled = false
		game.dmf.remove_injected_hud_elements(env.mod)
		env.mod.on_disabled()

		t.eq(runtime.attached, false)
		t.eq(r_element(game), nil)
		t.eq(game.world_markers:count("damage_indicator"), 3)
		t.eq(game.world_markers:count(), 0)
		t.eq(listener_count(game, "event_player_hud_created"), 0)

		local damage = {}

		for _, marker in ipairs(game.world_markers._markers_by_type.damage_indicator) do
			damage[marker.unit] = marker.widget.content.damage_taken
		end

		t.eq(damage.rager_1, 120, "at the damage already taken")
		t.eq(damage.rager_2, 0)

		-- DMF: the hooks come back, the element is injected, then on_enabled (toggling.lua:12-17).
		env.mod._enabled = true
		game.dmf.inject_hud_elements(env.mod)
		env.mod.on_enabled()

		t.eq(runtime.attached, r_element(game))
		t.eq(game.world_markers:count("damage_indicator"), 1)
		t.eq(runtime.has("rager_1"), true)
		t.eq(runtime.has("rager_2"), true)
		t.eq(listener_count(game, "event_player_hud_created"), 1)

		-- Vanilla bars asked for through the world-marker element's event: Healthbars' hook refuses one
		-- for an enemy it draws and passes one for a breed without Healthbars.
		add_enemy(game, "gunner_2", { breed = "renegade_gunner" })
		env.G.Managers.event:trigger("add_world_marker_unit", "damage_indicator", "rager_1")
		t.eq(game.world_markers:count("damage_indicator"), 1, "refused for an enemy Healthbars draws")
		env.G.Managers.event:trigger("add_world_marker_unit", "damage_indicator", "gunner_2")
		t.eq(game.world_markers:count("damage_indicator"), 2, "passed for a breed without Healthbars")
	end },

	{ "Path R: unloading at game exit tears nothing down; a reload leaves the old runtime inert and the new one attached, in the Psykhanium too", function(t)
		local game = new_game({ mode = "shooting_range" })
		local persistent = {}

		add_enemy(game, "rager_1")
		add_enemy(game, "rager_2")

		local old = load_r(t, game, persistent)

		create_hud(old, game)

		local old_runtime = old.mod._hb_runtime
		local old_element = r_element(game)

		game_frame(game)
		hit(game, "rager_1", 100)
		game_frame(game)
		game_frame(game)
		t.ok(#game.rays > 0, "a ray of the old runtime is on its way")

		-- DMF unloads the mod at game exit too (exit_game true), where the HUDs go anyway: nothing is torn
		-- down then.
		old.mod.on_unload(true)
		t.eq(old_runtime.attached, old_element, "game exit: still attached")
		t.eq(listener_count(game, "event_player_hud_created"), 1, "game exit: still listening")
		t.eq(game.world_markers:count("damage_indicator"), 0, "game exit: no vanilla bar handed back")

		-- DMF's reload: every injected element goes, then on_unload (dmf_loader.lua:89-92).
		game.dmf.remove_injected_hud_elements()
		old.mod.on_unload(false)
		t.eq(old_runtime.attached, false)
		t.eq(game.world_markers:count("damage_indicator"), 0, "no vanilla bar for the time between")

		-- While no Healthbars is loaded, the range hands out a vanilla bar.
		add_enemy(game, "rager_3")
		game.world_markers:add_marker("damage_indicator", "rager_3")

		local new = load_healthbars(t, game, persistent)

		new.mod.on_enabled()

		local new_runtime = new.mod._hb_runtime
		local new_element = r_element(game)

		t.ok(new_runtime ~= old_runtime)
		t.ok(new_element and new_element ~= old_element, "a new element")
		t.eq(new_runtime.attached, new_element)
		t.eq(new_runtime.has("rager_1"), true)
		t.eq(new_runtime.has("rager_3"), true)
		t.eq(#game.hud._elements_array, 1, "one element")
		t.eq(new.mod._world_markers, game.world_markers, "on_enabled tracked the world-marker element")
		t.eq(game.world_markers:count("damage_indicator"), 0, "the resync took the vanilla bar back")

		-- The old element and the old rays change nothing.
		local ignored = old_runtime.sight.n_ignored

		old_element:update(1 / 60, 99)
		old_element:draw(1 / 60, 99, game.ui_renderer, game.render_settings)
		game_frame(game)
		t.ok(old_runtime.sight.n_ignored > ignored, "the old ray's result was ignored")
		t.eq(old_runtime.records.n_recs + old_runtime.records.n_cands, 0)
		t.eq(listener_count(game, "event_player_hud_created"), 1, "only the new instance listens")
	end },

	{ "Path R: the HUD-created check warns when the element is missing, and once", function(t)
		local game = new_game()

		add_enemy(game, "rager_1")

		local env = load_r(t, game)

		-- DMF forgot the registration after a failed creation.
		game.dmf.elements.HudElementHealthbarsOverhead = nil
		create_hud(env, game)
		t.eq(r_element(game), nil)
		t.eq(#env:calls_of("warning"), 1)

		env.G.Managers.event:trigger("event_player_hud_created")
		t.eq(#env:calls_of("warning"), 1)
		t.eq(#env:calls_of("register_hud_element"), 0, "never registered again")
	end },
}
