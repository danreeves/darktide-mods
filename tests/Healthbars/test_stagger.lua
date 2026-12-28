-- The stagger estimate of a client: Healthbars follows the enemies' animation events itself, which
-- the game sends only by index (Healthbars.lua, on_minion_anim_event).
--
-- The engine's animation functions are stand-ins: each breed's state machine numbers its events its
-- own way, and every call on an enemy is logged. The mod only reads: playing an event by name fails.
-- Two tests run the game's files: its AnimationSystem with NetworkEventDelegate, and its breeds with
-- their actions.

local MOD_DIR = "Healthbars/scripts/mods/Healthbars/"
local RPC, RPC_FLOAT = "rpc_minion_anim_event", "rpc_minion_anim_event_variable_float"

-- Breeds with their behaviour tree and the events of their state machine, in the order of their
-- index. The mutator Mutant uses the Mutant's actions (cultist_mutant_mutator_breed.lua:29).
local BREEDS = {
	rager = { name = "renegade_berzerker", behavior_tree_name = "renegade_berzerker" },
	hound = { name = "chaos_hound", behavior_tree_name = "chaos_hound" },
	crusher = { name = "chaos_ogryn_executor", behavior_tree_name = "chaos_ogryn_executor" },
	mutant = { name = "cultist_mutant_mutator", behavior_tree_name = "cultist_mutant" },
	flies = { name = "nurgle_flies", behavior_tree_name = "nurgle_flies" },
	mutant_twin = { name = "cultist_mutant", behavior_tree_name = "cultist_mutant" },
	stranger = { name = "stranger", behavior_tree_name = "stranger" },
	flagellant = { name = "flagellant" },
	endless = { name = "endless", behavior_tree_name = "chaos_ogryn_executor" },
}
local EVENTS = {
	rager = { "idle", "stagger_fwd", "run_stagger", "stagger_finished", "attack", "stagger_bwd", "run_stagger_2" },
	hound = { "stagger_finished", "attack", "stagger_left", "idle", "stagger_fwd", "hit_reaction_left",
		"hit_reaction_forward", "stagger_inair_bwd", "leap_land" },
	crusher = { "hit_reaction_forward", "stagger_finished", "hit_reaction_left", "stagger_left" },
	mutant = { "attack", "stagger_finished", "stagger_hit_wall" },
	flies = { "idle", "stagger_fwd", "stagger_finished" },
	mutant_twin = { "stagger_hit_wall", "attack", "stagger_finished" },
	stranger = { "stagger_fwd", "stagger_finished" },
	flagellant = { "stagger_fwd", "stagger_finished" },
	endless = { "attack", "stagger_left" },
}
-- As in the game's breed actions: names in nested tables, in lists or alone, and other data.
local BREED_ACTIONS = {
	renegade_berzerker = {
		name = "renegade_berzerker",
		stagger = {
			stagger_anims = {
				light = { fwd = { "stagger_fwd" }, bwd = { "stagger_bwd", "not_in_the_state_machine" } },
				heavy = { fwd = { "stagger_fwd" } },
			},
			stagger_duration_mods = { stagger_fwd = 0.8 },
		},
		follow = { running_stagger_anim_left = "run_stagger", running_stagger_anim_right = { "run_stagger_2" } },
	},
	chaos_hound = {
		name = "chaos_hound",
		-- Its sticky staggers use the flinches' animations.
		stagger = { stagger_anims = {
			light = { left = { "stagger_left" } },
			sticky = { fwd = { "hit_reaction_forward" }, left = { "hit_reaction_left" } },
		} },
		leap = { in_air_staggers = { "stagger_inair_bwd" }, land_anim_event = "leap_land" },
	},
	chaos_ogryn_executor = {
		name = "chaos_ogryn_executor",
		stagger = { stagger_anims = { light = { left = { "stagger_left" } } } },
	},
	cultist_mutant = {
		name = "cultist_mutant",
		stagger = { stagger_anims = { wall = { "stagger_hit_wall" } } },
	},
	nurgle_flies = { name = "nurgle_flies", move = { anim_events = { "idle" } } },
}

local function index_of(events, kind, event_name)
	for i = 1, #events[kind] do
		if events[kind][i] == event_name then
			return i
		end
	end

	error("no event " .. event_name)
end

-- A client's game with the mod loaded and enabled: `w.classes.AnimationSystem` has the two RPC
-- functions, over which w:hook_up() puts the mod's hooks as DMF does (hooks.lua:178-215): after the
-- game's function, with the same arguments, each with a switch and protected (w.errors counts).
-- Options: animation_system instead of those two functions, breeds, events and actions instead of
-- the tables above, no_lookup for an engine without the lookup, late_class for a game that has not
-- loaded AnimationSystem yet (w:load_class() does).
local function new_world(t, settings, options)
	options = options or {}

	local BREEDS, EVENTS = options.breeds or BREEDS, options.events or EVENTS
	local env = t.Env.new({ settings = settings or { stagger = true },
		modules = { ["scripts/settings/breed/breed_actions"] = options.actions or BREED_ACTIONS } })
	local G = env.G
	local w = { env = env, G = G, units = {}, log = {}, network = {}, hooks = {}, n_hooked = 0, errors = 0 }

	local function logged(name, unit, value)
		w.log[#w.log + 1] = name .. " " .. unit .. (value and " " .. tostring(value) or "")
	end

	G.Unit.has_animation_state_machine = function(unit)
		return w.units[unit].state_machine ~= false
	end
	-- The index that playing the event returns, or no value without the event.
	G.Unit.index_by_animation_event = not options.no_lookup and function(unit, event_name)
		local u = w.units[unit]

		t.ok(u.state_machine ~= false, "the engine raises without a state machine")

		if w.engine_error == u.kind then
			error("engine error")
		end

		logged("read", unit, event_name)

		for i = 1, #EVENTS[u.kind] do
			if EVENTS[u.kind][i] == event_name then
				return i
			end
		end
	end or nil
	G.Unit.animation_event = function()
		error("the mod plays an event")
	end
	G.Unit.animation_event_by_index = function(unit, index)
		w.units[unit].state = "in " .. EVENTS[w.units[unit].kind][index]
		logged("event", unit, index)
	end
	G.Unit.animation_get_state = function(unit)
		return { w.units[unit].state }, 1
	end
	G.Unit.animation_set_variable = function(unit, index, value)
		logged("variable", unit, index .. "=" .. value)
	end

	G.Managers.state.unit_spawner = {
		unit = function(_, unit_id, is_level_unit)
			return not is_level_unit and w.network[unit_id] or nil
		end,
	}

	w.classes = { AnimationSystem = options.animation_system or {
		[RPC] = function(_, _, unit_id, index)
			if w.network[unit_id] then
				G.Unit.animation_event_by_index(w.network[unit_id], index)
			end

			return "returned", unit_id
		end,
		[RPC_FLOAT] = function(_, channel_id, unit_id, index, ...)
			w.variables = { channel_id, ... }
			G.Unit.animation_event_by_index(w.network[unit_id], index)
		end,
	} }

	function w:spawn(unit, kind, no_unit_data)
		self.units[unit] = { kind = kind, state = "in idle" }
		self.network[#self.network + 1] = unit
		env.units[unit] = {
			unit_data_system = not no_unit_data and {
				breed = function()
					return BREEDS[kind]
				end,
			} or nil,
		}

		return #self.network
	end

	-- One hook call of the mod, as DMF runs it. A switch without its hook does nothing.
	local function apply(call)
		local class = w.classes[call.args[1]]
		local method = call.args[2]

		if call.kind == "hook_safe" then
			local hook = { active = true }
			local original, handler = class[method], call.args[3]

			w.hooks[method] = hook
			w.n_hooked = w.n_hooked + 1
			class[method] = function(...)
				original(...)

				if hook.active and not pcall(handler, ...) then
					w.errors = w.errors + 1
				end
			end
		elseif w.hooks[method] then
			w.hooks[method].active = call.kind == "hook_enable"
		end
	end

	local late_class, queue = options.late_class and w.classes.AnimationSystem, {}

	if late_class then
		w.classes.AnimationSystem = nil
	end

	-- As the mod loader makes it: a class that is not loaded reads as its name.
	G.CLASS = setmetatable({ AnimationSystem = w.classes.AnimationSystem }, {
		__index = function(_, name)
			return name
		end,
	})

	-- DMF puts the hooks of the calls so far over the class, and switches them. Calls for a class
	-- that is not loaded yet wait in a queue.
	function w:hook_up()
		for i = self.n_calls or 1, #env.calls do
			local call = env.calls[i]

			if self.classes[call.args[1]] then
				apply(call)
			elseif call.args[1] == "AnimationSystem" then
				queue[#queue + 1] = call
			end
		end

		self.n_calls = #env.calls + 1
	end

	-- The first level loads the class, and DMF runs its queue from the last call to the first
	-- (hooks.lua:257-279).
	function w:load_class()
		self.classes.AnimationSystem = late_class
		G.CLASS.AnimationSystem = late_class

		for i = #queue, 1, -1 do
			apply(queue[i])
		end
	end

	-- A HUD with world markers is created, after the level's extension systems.
	function w:new_hud()
		for _, call in ipairs(env:calls_of("hook_safe")) do
			if call.args[1] == "HudElementWorldMarkers" and call.args[2] == "init" then
				call.args[3]({ _markers = {}, _markers_by_type = {}, _marker_templates = {} })
			end
		end

		self:hook_up()
	end

	-- The server's event arrives.
	function w:event(id, event_name, rpc, ...)
		local system = self.classes.AnimationSystem
		local index = event_name

		if type(event_name) == "string" then
			index = index_of(EVENTS, self.units[self.network[id]].kind, event_name)
		end

		return system[rpc or RPC](system, 5, id, index, ...)
	end

	function w:set(value)
		env.mod:set("stagger", value, true)
		self:hook_up()
	end

	-- The unit goes, with its extensions and its network id.
	function w:delete(id)
		self.units[self.network[id]] = nil
		env.units[self.network[id]] = nil
		self.network[id] = nil
	end

	function w:load()
		env.mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")
		env:load(MOD_DIR .. "Healthbars.lua")
		env.mod.on_enabled()
		self:hook_up()
	end

	-- DMF's reload: on_unload, the hooks go, and the files run again on a new mod object.
	function w:reload()
		env.mod.on_unload(false)

		for _, hook in pairs(self.hooks) do
			hook.active = false
		end

		env.mod = env:add_mod("Healthbars")
		self:load()
	end

	-- The hook calls of any kind for the animation functions, as "hook_safe AnimationSystem.method".
	function w:animation_calls()
		local calls = {}

		for i = 1, #env.calls do
			local call = env.calls[i]
			local target = call.args[1]

			if target == "AnimationSystem" or target == "MinionAnimationExtension" then
				calls[#calls + 1] = call.kind .. " " .. target .. "." .. call.args[2]
			end
		end

		return calls
	end

	-- How often anything in the log starts with `what`.
	function w:count(what)
		local n = 0

		for i = 1, #self.log do
			if self.log[i]:sub(1, #what) == what then
				n = n + 1
			end
		end

		return n
	end

	function w:started(unit)
		return env.mod._estimated_stagger_start_times[unit]
	end

	w:load()

	return w
end

-- The game's own breeds with their actions (breeds.lua, breed_actions.lua). Anything stands in for
-- what these files need from elsewhere, as no name of an animation comes from there.
local function game_breeds(t)
	local mt = {}

	local function anything()
		return setmetatable({}, mt)
	end

	local function number()
		return 1
	end

	mt.__index = function(self, key)
		local value = anything()

		rawset(self, key, value)

		return value
	end
	mt.__call, mt.__concat = anything, anything
	mt.__add, mt.__sub, mt.__mul, mt.__div, mt.__unm = number, number, number, number, number

	local G = setmetatable({}, mt)
	local loaded = {}

	for _, name in ipairs({ "pairs", "ipairs", "next", "type", "tostring", "tonumber", "select", "unpack", "error",
		"rawget", "rawset", "setmetatable", "getmetatable", "string" }) do
		G[name] = _G[name]
	end

	G.math = setmetatable({}, { __index = function(_, key)
		return math[key] or number
	end })
	G.table = setmetatable({ insert = table.insert, enum = t.Env.enum, clone = t.Env.deep_clone }, mt)
	G.settings = function(_, value)
		return value
	end
	G.require = function(path)
		if loaded[path] == nil then
			local own = path:find("^scripts/settings/breed/breeds") or path:find("^scripts/settings/breed/breed_actions")

			if own then
				local chunk = assert(loadfile(t.Env.game_source() .. path .. ".lua"))

				loaded[path] = setfenv(chunk, G)() or true
			else
				loaded[path] = anything()
			end
		end

		return loaded[path]
	end

	return G.require("scripts/settings/breed/breeds"), G.require("scripts/settings/breed/breed_actions"),
		setfenv(assert(loadfile(t.Env.game_source() .. "scripts/settings/damage/impact_effect_settings.lua")), G)()
end

-- Adds every string in a value to a list, each once.
local function add_names(list, value)
	if type(value) == "table" then
		for _, child in pairs(value) do
			add_names(list, child)
		end
	elseif type(value) == "string" and not list[value] then
		list[value] = true
		list[#list + 1] = value
	end
end

return {
	{ "a client's estimate starts with a stagger's animation event and ends with stagger_finished", function(t)
		local w = new_world(t)
		local id = w:spawn("a", "rager")

		w.env.t = 10
		w:event(id, "idle")
		t.eq(w:started("a"), nil, "no stagger")
		w:event(id, "stagger_fwd")
		t.eq(w:started("a"), 10)

		-- A new stagger starts the estimate again, with the state still to be read.
		w.env.mod._estimated_stagger_states.a = "in stagger_fwd"
		w.env.t = 11
		w:event(id, "stagger_bwd")
		t.eq(w:started("a"), 11)
		t.eq(w.env.mod._estimated_stagger_states.a, nil)
		w:event(id, "attack")
		t.eq(w:started("a"), 11, "another event changes nothing")
		w.env.mod._estimated_stagger_states.a = "in stagger_bwd"
		w:event(id, "stagger_finished")
		t.eq(w:started("a"), nil)
		t.eq(w.env.mod._estimated_stagger_states.a, nil)

		-- A stagger while running, to either side.
		for _, name in ipairs({ "run_stagger", "run_stagger_2" }) do
			w:event(id, name)
			t.eq(w:started("a"), 11, name)
			w:event(id, "stagger_finished")
		end

		t.eq(w.errors, 0)
	end },

	{ "one hook: the enemies' animation message without a variable, after the game's own function", function(t)
		local w = new_world(t)
		local id = w:spawn("a", "rager")

		t.same(w:animation_calls(), { "hook_safe AnimationSystem." .. RPC })

		-- Only the companion's speed comes with a variable (minion_movement.lua:798).
		w:event(id, "stagger_fwd", RPC_FLOAT, 3, 0.5, "speed")
		t.eq(w:started("a"), nil)
		t.same(w.variables, { 5, 3, 0.5, "speed" }, "the game gets every argument")
	end },

	{ "without the engine's lookup nothing is hooked or estimated: one log line, and the host's staggers stay", function(t)
		local w = new_world(t, {}, { no_lookup = true })
		local id = w:spawn("a", "rager")

		t.eq(#w.env:calls_of("warning"), 0, "nobody asked for staggers yet")

		for _ = 1, 2 do
			w:set(true)
			w:event(id, "stagger_fwd")
			t.eq(w:started("a"), nil)
			w:set(false)
		end

		w:set(true)
		w.env.mod.on_disabled()
		w.env.mod.on_enabled()

		local warnings = w.env:calls_of("warning")

		t.eq(#warnings, 1)
		t.ok(warnings[1].args[1]:find("Unit.index_by_animation_event", 1, true))
		t.same(w:animation_calls(), {})
		t.eq(w.errors, 0)

		local hooked = {}

		for _, call in ipairs(w.env:calls_of("hook_safe")) do
			hooked[call.args[1] .. "." .. call.args[2]] = true
		end

		t.ok(hooked["BtStaggerAction.enter"] and hooked["BtStaggerAction.leave"], "the host's hooks")
		t.eq(#new_world(t).env:calls_of("warning"), 0, "with the lookup no line")
	end },

	{ "a flinch is no stagger: on a hound, whose staggers use the same animations, and on a Crusher", function(t)
		local w = new_world(t)
		local hound, crusher = w:spawn("hound", "hound"), w:spawn("crusher", "crusher")

		for _, name in ipairs({ "hit_reaction_left", "hit_reaction_forward" }) do
			w:event(hound, name)
			t.eq(w:started("hound"), nil, name)
			w:event(crusher, name)
			t.eq(w:started("crusher"), nil, name)
		end

		w:event(hound, "stagger_left")
		w:event(crusher, "stagger_left")
		t.eq(w:started("hound"), 0)
		t.eq(w:started("crusher"), 0)

		-- A flinch in a stagger neither ends it nor starts it again.
		w.env.t = 1
		w:event(hound, "hit_reaction_left")
		w:event(crusher, "hit_reaction_left")
		t.eq(w:started("hound"), 0)
		t.eq(w:started("crusher"), 0)
		t.eq(w.errors, 0)
	end },

	{ "a hound staggered in its leap", function(t)
		local w = new_world(t)
		local id = w:spawn("hound", "hound")

		w:event(id, "stagger_inair_bwd")
		t.eq(w:started("hound"), 0)
		w.env.t = 1
		w:event(id, "leap_land")
		t.eq(w:started("hound"), 0, "its landing is no stagger")
	end },

	{ "a breed's own stagger events are read once, from its first enemy, and nothing is played", function(t)
		local w = new_world(t)
		local a, b = w:spawn("a", "rager"), w:spawn("b", "rager")

		w:event(a, "idle")
		t.ok(w:count("read a stagger_fwd") > 0)
		t.ok(w:count("read a stagger_bwd") > 0)
		t.ok(w:count("read a run_stagger") > 0)
		t.eq(w:count("read a stagger_finished"), 1)
		t.eq(w:count("read a not_in_the_state_machine"), 1)
		t.eq(w:count("read a stagger_left"), 0, "another breed's")

		local reads = w:count("read")

		w:event(a, "stagger_fwd")
		w:event(b, "stagger_fwd")
		t.eq(w:count("read"), reads, "neither again nor for the second enemy")
		t.eq(w:started("b"), 0)

		-- Another breed's state machine numbers its events its own way: 5 is a Rager's attack and the
		-- Hound's stagger_fwd, which is no stagger of the Hound's own actions.
		local c = w:spawn("c", "hound")

		w:event(c, 3)
		t.eq(w:started("c"), 0, "stagger_left")
		w:event(c, 1)
		t.eq(w:started("c"), nil, "stagger_finished")
		w:event(c, 5)
		t.eq(w:started("c"), nil)
		w:event(a, "stagger_finished")
		w:event(a, 3)
		t.eq(w:started("a"), 0, "3 is the Rager's run_stagger")
		t.eq(w:count("event"), 8, "the game's function ran once per event")
		t.eq(w.errors, 0)
	end },

	{ "a breed with another breed's behaviour tree has that breed's staggers", function(t)
		local w = new_world(t)

		w:event(w:spawn("m", "mutant"), "stagger_hit_wall")
		t.eq(w:started("m"), 0)

		-- Two breeds with one behaviour tree, but each with its own state machine.
		w:event(w:spawn("twin", "mutant_twin"), "attack")
		t.eq(w:started("twin"), nil, "2 is the first Mutant's stagger_finished")
		w:event(2, "stagger_hit_wall")
		t.eq(w:started("twin"), 0, "1 is the first Mutant's attack")
		w:event(2, "stagger_finished")
		t.eq(w:started("twin"), nil, "3 is the first Mutant's stagger_hit_wall")
		w:event(1, "attack")
		t.eq(w:started("m"), 0)
		t.eq(w.errors, 0)
	end },

	{ "a breed without actions or a behaviour tree has no staggers; one without stagger_finished has them", function(t)
		local w = new_world(t)

		for _, kind in ipairs({ "stranger", "flagellant" }) do
			local id = w:spawn(kind, kind)

			w:event(id, "stagger_fwd")
			w:event(id, "stagger_finished")
			w:event(id, "stagger_fwd")
			t.eq(w:started(kind), nil, kind)
			t.eq(w:count("read " .. kind), 1, kind .. ": only the end of a stagger")
		end

		local id = w:spawn("endless", "endless")

		w:event(id, "stagger_left")
		t.eq(w:started("endless"), 0)
		w.env.t = 1
		w:event(id, "attack")
		t.eq(w:started("endless"), 0)
		t.eq(w.errors, 0)
	end },

	{ "an error while a breed's events are read is raised once, and only that breed has no estimate", function(t)
		local w = new_world(t)
		local a, b, c = w:spawn("a", "rager"), w:spawn("b", "rager"), w:spawn("c", "hound")

		w.engine_error = "rager"

		for _ = 1, 3 do
			w:event(a, "stagger_fwd")
			w:event(b, "stagger_fwd")
		end

		t.eq(w:count("event"), 6, "the game goes on")
		t.eq(w.errors, 1)
		t.eq(w:started("a"), nil)
		w:event(c, "stagger_left")
		t.eq(w:started("c"), 0, "another breed")
	end },

	{ "an enemy without a state machine is passed over, and its breed is asked again later", function(t)
		local w = new_world(t)
		local a, b = w:spawn("a", "rager"), w:spawn("b", "rager")

		w.units.a.state_machine = false
		w:event(a, "stagger_fwd")
		t.eq(w:count("read"), 0)
		t.eq(w:started("a"), nil)
		w:event(b, "stagger_fwd")
		t.eq(w:started("b"), 0)
	end },

	{ "units without a breed or staggers, unknown units and a missing gameplay timer are passed over", function(t)
		local w = new_world(t)

		w:event(w:spawn("prop", "rager", true), "stagger_fwd")
		t.eq(w:started("prop"), nil)

		-- An event of this name, but no stagger among the breed's actions.
		local flies = w:spawn("flies", "flies")

		w:event(flies, "stagger_fwd")
		w:event(flies, "stagger_fwd")
		t.eq(w:started("flies"), nil)
		t.eq(w:count("read flies"), 1, "only the end of a stagger")

		w.classes.AnimationSystem[RPC](nil, 5, 99, 2)
		t.eq(w:count("event"), 3)

		-- A client registers the timer once its clock is synced.
		local id = w:spawn("a", "rager")

		w.env:set_gameplay_clock(false)
		w:event(id, "stagger_fwd")
		t.eq(w:started("a"), nil)
		w.env:set_gameplay_clock({ offset = 2 })
		w:event(id, "stagger_fwd")
		t.eq(w:started("a"), 2)
		t.eq(w.errors, 0)
	end },

	{ "a dead enemy: its stagger ends with it, and events after it is gone are passed over", function(t)
		local w = new_world(t)
		local id = w:spawn("a", "rager")
		local system = w.classes.AnimationSystem

		w:event(id, "stagger_fwd")
		t.eq(w:started("a"), 0)

		-- The server ends a stagger before the death's own animation (bt_stagger_action.lua:234-238).
		w.G.HEALTH_ALIVE.a = nil
		w:event(id, "stagger_finished")
		t.eq(w:started("a"), nil)
		t.eq(w.env.mod._estimated_stagger_states.a, nil)

		-- Its extensions go first, then the unit.
		w.env.units.a = nil
		w:event(id, "stagger_fwd")
		t.eq(w:started("a"), nil)
		w:delete(id)
		system[RPC](system, 5, id, index_of(EVENTS, "rager", "stagger_fwd"))
		t.eq(w:started("a"), nil)
		t.eq(w.errors, 0)
	end },

	{ "a reload drops the estimates, and the new load reads the events and follows them alone", function(t)
		local w = new_world(t)
		local id = w:spawn("a", "rager")

		w:event(id, "stagger_fwd")

		local old, reads = w.env.mod, w:count("read")

		t.eq(old._estimated_stagger_start_times.a, 0)
		w:reload()
		t.eq(old._estimated_stagger_start_times.a, nil, "the old load's estimate")
		t.eq(w:started("a"), nil)

		w.env.t = 1
		w:event(id, "stagger_bwd")
		t.eq(w:started("a"), 1)
		t.eq(old._estimated_stagger_start_times.a, nil, "the old load is out")
		t.eq(w:count("read"), 2 * reads, "a breed is read once per load")
		t.eq(w.errors, 0)
	end },

	{ "Show Stagger off hooks no animation event; turned on in a mission the next event counts, off it stops", function(t)
		local w = new_world(t, {})
		local id = w:spawn("a", "rager")

		t.eq(w.n_hooked, 0)
		w:event(id, "stagger_fwd")
		t.eq(w:count("read"), 0)
		t.eq(w:started("a"), nil)

		w:set(true)
		t.eq(w.n_hooked, 1)
		w:event(id, "stagger_fwd")
		t.eq(w:started("a"), 0)

		w:set(false)
		t.eq(w:started("a"), nil, "what was recorded goes with the setting")
		w:event(id, "stagger_fwd")
		t.eq(w:started("a"), nil)

		w:set(true)
		t.eq(w.n_hooked, 1, "switched, not hooked again")
		w:event(id, "stagger_fwd")
		t.eq(w:started("a"), 0)
		t.eq(w:count("read a stagger_finished"), 1, "the events are still known")

		w.env.mod.on_disabled()
		t.eq(w:started("a"), nil, "and when the mod is disabled")
	end },

	{ "Show Stagger turned off or on while the mod is disabled counts once it is enabled again", function(t)
		local w = new_world(t)
		local id = w:spawn("a", "rager")
		local mod = w.env.mod

		-- DMF switches all of the mod's hooks, then tells the mod (toggling.lua:12-22).
		local function toggle(enabled)
			mod._enabled = enabled
			w.hooks[RPC].active = enabled
			mod[enabled and "on_enabled" or "on_disabled"]()
			w:hook_up()
		end

		toggle(false)
		w:set(false)
		toggle(true)
		w:event(id, "stagger_fwd")
		t.eq(w:started("a"), nil, "turned off")
		toggle(false)
		w:set(true)
		w:event(id, "stagger_fwd")
		t.eq(w:started("a"), nil, "still disabled")
		toggle(true)
		w:event(id, "stagger_fwd")
		t.eq(w:started("a"), 0, "turned on")
		t.eq(w.n_hooked, 1)
	end },

	-- What the player does before the game has loaded AnimationSystem: DMF would keep hook calls for it
	-- and run them in reverse, so none is made.
	{ "the hook waits for the first level, and follows what Show Stagger is by then", function(t)
		for _, case in ipairs({
			{ "on from the start", true, {}, true },
			{ "turned on", false, { true }, true },
			{ "turned off", true, { false }, false },
			{ "turned off and on", true, { false, true }, true },
			{ "turned on and off", false, { true, false }, false },
		}) do
			local where, changes, on = case[1], case[3], case[4]
			local w = new_world(t, { stagger = case[2] }, { late_class = true })

			for i = 1, #changes do
				w:set(changes[i])
			end

			t.eq(#w:animation_calls(), 0, where .. ": nothing for DMF to keep")
			w:load_class()
			w:new_hud()

			local id = w:spawn("a", "rager")

			w:event(id, "stagger_fwd")
			t.eq(w.n_hooked, on and 1 or 0, where)
			t.eq(w:count("read") > 0, on, where .. ": the breed's events are read")
			t.eq(w:started("a"), on and 0 or nil, where)

			w:set(not on)
			w:event(id, "stagger_fwd")
			t.eq(w:started("a"), not on and 0 or nil, where .. ": and changed in the mission")
			t.eq(w.n_hooked, 1, where)
			t.eq(w.errors, 0, where)
		end
	end },

	-- on_game_state_changed reads the settings again, but switches no hook.
	{ "a setting that changed without a notification switches the hook at the next HUD", function(t)
		local w = new_world(t)
		local id = w:spawn("a", "rager")

		for _, on in ipairs({ false, true }) do
			w.env.mod:set("stagger", on)
			w.env.mod.on_game_state_changed("enter", "StateGameplay")
			w:new_hud()
			t.eq(w.hooks[RPC].active, on)
			w:event(id, "stagger_fwd")
			t.eq(w:started("a"), on and 0 or nil)
		end

		t.eq(w.n_hooked, 1)
	end },

	{ "the Stagger indicator shows the estimate without a time, until the animation changes or 5 s are over", function(t)
		local w = new_world(t, { stagger = true, stagger_display = "time", renegade_berzerker_enabled = true })
		local id = w:spawn("a", "rager")
		local Status = w.env:load(MOD_DIR .. "HealthbarsCore.lua").get_status()

		Status.refresh(1, false)

		local st = Status.new_state(BREEDS.rager, 0)
		local no_buffs = { _buffs = {}, _keywords = {} }

		-- Polls at a time, returns how many indicators are on.
		local function shown(at)
			w.env.t = at
			Status.poll(st, no_buffs, "a", 3)

			return st.n
		end

		w.env.t = 10
		w:event(id, "stagger_fwd")
		t.eq(shown(10), 1)
		t.eq(st.time[st.list[1]], false, "no time")
		t.eq(shown(10.1), 1, "the state is read")
		t.eq(shown(11), 1)
		w.units.a.state = "in idle"
		t.eq(shown(11.1), 0, "another animation")

		w:event(id, "stagger_fwd")
		t.eq(shown(16), 1)
		t.eq(shown(16.2), 0, "the 5 s")

		w:event(id, "stagger_fwd")
		t.eq(shown(16.3), 1)
		w:event(id, "stagger_finished")
		t.eq(shown(16.4), 0, "the stagger's end")
	end },

	{ "an event of a known breed builds no table, string or closure", function(t)
		local w = new_world(t)
		local id = w:spawn("a", "rager")
		local system = w.classes.AnimationSystem

		-- Without the stand-ins' log.
		w.G.Unit.animation_event_by_index = function() end
		w:event(id, "stagger_fwd")
		w:event(id, "stagger_finished")

		local start, finish = index_of(EVENTS, "rager", "stagger_fwd"), index_of(EVENTS, "rager", "stagger_finished")

		collectgarbage()
		collectgarbage("stop")

		local before = collectgarbage("count")

		-- With another index each time, as a string that is there already costs no memory.
		for i = 1, 1000 do
			system[RPC](system, 5, id, start)
			system[RPC](system, 5, id, 1000 + i)
			system[RPC](system, 5, id, finish)
		end

		local after = collectgarbage("count")

		collectgarbage("restart")
		t.eq(after, before)
	end },

	{ "Animation Events is not needed: the mod neither asks for it nor loads after it", function(t)
		local w = new_world(t)
		local file = assert(io.open(t.root .. "Healthbars/info.json", "rb"))
		local info = file:read("*a")

		file:close()
		t.ok(info:find('"self_after": %[%s*%]'), "info.json: self_after is empty")
		t.eq(info:find("animation_events", 1, true), nil)
		t.eq(w.env.mod.on_all_mods_loaded, nil)
		t.eq(w.env.mod._animation_events_available, nil)
	end },

	{ "the game's AnimationSystem and network events: a hook added in a mission is reached", function(t)
		t.need_game_source()

		local game = t.Env.new({ modules = {
			["scripts/extension_systems/animation/authoritative_player_unit_animation_extension"] = true,
			["scripts/extension_systems/animation/minion_animation_extension"] = true,
			["scripts/extension_systems/animation/player_husk_animation_extension"] = true,
			["scripts/extension_systems/animation/player_unit_animation_extension"] = true,
			["scripts/extension_systems/animation/prop_animation_extension"] = true,
			["scripts/extension_systems/animation/anim_callback_templates"] = {},
		} })

		game.G.class("ExtensionSystemBase").init = function(self, delegate)
			self._network_event_delegate = delegate
		end

		local AnimationSystem = game:load_game("scripts/extension_systems/animation/animation_system")
		local Delegate = game:load_game("scripts/managers/multiplayer/network_event_delegate")
		local w = new_world(t, {}, { animation_system = AnimationSystem })
		local id = w:spawn("a", "rager")

		game.G.Unit, game.G.Managers, game.G.ScriptUnit = w.G.Unit, w.G.Managers, w.G.ScriptUnit

		-- The mission starts with Show Stagger off, so the system registers its unhooked functions.
		local delegate = Delegate:new()
		local system = AnimationSystem:new(delegate)
		local start = index_of(EVENTS, "rager", "stagger_fwd")

		t.ok(system)
		delegate.event_table[RPC](nil, 5, id, start)
		t.eq(w:count("event a"), 1)
		t.eq(w:started("a"), nil)

		w:set(true)
		delegate.event_table[RPC](nil, 5, id, start)
		t.eq(w:started("a"), 0)
		t.eq(w:count("event a " .. start), 2)
		delegate.event_table[RPC](nil, 5, id, index_of(EVENTS, "rager", "stagger_finished"))
		t.eq(w:started("a"), nil)
		t.eq(w.errors, 0)
	end },

	-- Each breed's stand-in state machine knows the names of its staggers, all flinches of the game
	-- and stagger_finished. The flinches are those that ImpactEffect.play can choose
	-- (impact_effect.lua:59-68, 330-365).
	{ "the game's breeds: every stagger but those with a flinch's animation starts an estimate, no flinch does", function(t)
		t.need_game_source()

		local breeds, actions, impact_effect_settings = game_breeds(t)
		local flinches, events, tree_breeds = {}, {}, {}
		local n_breeds, n_staggers, shared = 0, 0, {}

		add_names(flinches, impact_effect_settings.impact_anim)

		for name, breed in pairs(breeds) do
			if type(rawget(breed, "behavior_tree_name")) == "string" then
				tree_breeds[name] = breed
				add_names(flinches, rawget(breed, "impact_anim_override"))
				add_names(flinches, rawget(breed, "hit_zone_hit_reactions"))
			end
		end

		t.ok(#flinches > 10, "the flinches: " .. #flinches)

		for name, breed in pairs(tree_breeds) do
			local staggers = {}

			for _, action_data in pairs(actions[breed.behavior_tree_name]) do
				if type(action_data) == "table" then
					for _, field in ipairs({ "stagger_anims", "running_stagger_anim_left", "running_stagger_anim_right",
						"in_air_staggers" }) do
						add_names(staggers, rawget(action_data, field))
					end
				end
			end

			events[name] = { "stagger_finished" }
			add_names(events[name], staggers)
			add_names(events[name], flinches)
			tree_breeds[name].staggers = staggers
		end

		local w = new_world(t, nil, { breeds = tree_breeds, events = events, actions = actions })

		for name, breed in pairs(tree_breeds) do
			local id = w:spawn(name, name)

			for _, event_name in ipairs(flinches) do
				w:event(id, event_name)
				t.eq(w:started(name), nil, name .. " " .. event_name)
			end

			for _, event_name in ipairs(breed.staggers) do
				if flinches[event_name] then
					shared[name] = true
				else
					w:event(id, event_name)
					t.eq(w:started(name), 0, name .. " " .. event_name)
					w:event(id, "stagger_finished")
					t.eq(w:started(name), nil, name)
					n_staggers = n_staggers + 1
				end
			end

			n_breeds = n_breeds + 1
		end

		t.ok(n_breeds > 50 and n_staggers > 1000, n_breeds .. " breeds, " .. n_staggers .. " staggers")
		t.same(shared, { chaos_hound = true, chaos_hound_mutator = true, chaos_armored_hound = true })
		t.eq(w.errors, 0)
	end },
}
