-- Runs one Healthbars marker outside the game: the real template, on_enter and update_function,
-- on a widget built from the template's own definition, for one enemy whose health the test
-- controls. Frames are driven by hand with driver:update(dt).

local Driver = {}
Driver.__index = Driver

local BREED = {
	name = "renegade_berzerker",
	display_name = "loc_breed_display_name_renegade_berzerker",
	tags = { minion = true, elite = true },
	hit_zone_weakspot_types = {},
}

-- The unit's game object, for its shield fields.
local GAME_OBJECT_ID = 7

local DEFAULT_FEATURES = {
	enabled = true,
	show_healthbar = true,
	show_damage_numbers = false,
	show_dps = false,
	show_info_label = false,
	info_label_content = "armour_type",
	show_dots = false,
	show_debuffs = false,
}

-- options:
--   settings      = { setting_id = value }      -- mod:get values
--   features      = { show_dps = true, ... }     -- the breed's per-enemy features
--   max_health    = number                      -- the unit's own max health (default 1500)
--   breed_health  = number                      -- the difficulty manager's base value (default 1000)
--   damage        = number                      -- damage taken before the marker exists
--   shield        = { health, max }             -- the unit has a shield, read from its game object
--   game_modules  = { path, ... }               -- game files to run instead of their stand-ins
--                                                  (Env.new's game_modules), e.g. the real
--                                                  HudHealthBarLogic
function Driver.new(t, options)
	options = options or {}

	local Env = t.Env
	local env = Env.new({ settings = options.settings or {}, game_modules = options.game_modules })
	local G = env.G

	env.mod._localization = env:load("Healthbars/scripts/mods/Healthbars/Healthbars_localization.lua")

	local template = env:load("Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua")
	local features = {}

	for k, v in pairs(DEFAULT_FEATURES) do
		features[k] = v
	end

	for k, v in pairs(options.features or {}) do
		features[k] = v
	end

	env.mod._healthbar_breed_features = { [BREED.name] = features }

	-- The per-unit caches Healthbars.lua creates at load.
	for _, name in ipairs({ "_custom_marker_units", "_last_hit_time", "_last_hit_weakspot", "_last_hit_was_critical",
		"_stagger_end_times", "_estimated_stagger_start_times", "_estimated_stagger_states" }) do
		env.mod[name] = setmetatable({}, { __mode = "k" })
	end

	local health = {
		alive = true,
		max = options.max_health or 1500,
		damage = options.damage or 0,
		max_reads = 0,
		-- Calls per getter. On a client each of these reads game-session fields.
		reads = { damage_taken = 0, total_damage_taken = 0, current_health_percent = 0 },
	}
	local health_extension = {
		is_alive = function()
			return health.alive
		end,
		current_health_percent = function()
			health.reads.current_health_percent = health.reads.current_health_percent + 1

			return math.max(0, 1 - health.damage / health.max)
		end,
		-- Both health extensions cap the total at the unit's health
		-- (health_extension.lua:98-100, husk_health_extension.lua:75-79).
		total_damage_taken = function()
			health.reads.total_damage_taken = health.reads.total_damage_taken + 1

			return math.min(health.max, health.damage)
		end,
		-- The host's own damage counter is not capped (health_extension.lua:94-96).
		damage_taken = function()
			health.reads.damage_taken = health.reads.damage_taken + 1

			return health.damage
		end,
		max_health = function()
			health.max_reads = health.max_reads + 1

			return health.max
		end,
		last_damaging_unit = function()
			return nil
		end,
		last_hit_zone_name = function()
			return nil
		end,
		was_hit_by_critical_hit_this_render_frame = function()
			return false
		end,
	}

	G.Managers.state.difficulty = {
		get_minion_max_health = function()
			return options.breed_health or 1000
		end,
	}

	local unit = "enemy"

	env.units[unit] = {
		unit_data_system = {
			breed = function()
				return BREED
			end,
		},
	}
	G.ALIVE[unit] = 1
	G.HEALTH_ALIVE[unit] = true

	-- A shield is read from the unit's game object, as get_minion_shield_health in
	-- HealthbarMarker.lua does.
	if options.shield then
		env.units[unit].shield_system = {}
		env.game_objects[GAME_OBJECT_ID] = {
			shield_health = options.shield[1],
			shield_max_health = options.shield[2],
		}
		G.Managers.state.game_session = {
			game_session = function()
				return "game_session"
			end,
		}
		G.Managers.state.unit_spawner = {
			game_object_id = function(_, some_unit)
				return some_unit == unit and GAME_OBJECT_ID or nil
			end,
		}
	end

	local definition = template.create_widget_defintion(template, "pivot")
	local widget = {
		visible = true,
		alpha_multiplier = 0,
		content = Env.deep_clone(definition.content),
		style = Env.deep_clone(definition.style),
		passes = definition.passes,
	}
	local marker_template = Env.deep_clone(template)
	local marker = { id = 1, type = template.name, unit = unit, widget = widget, template = marker_template, draw = true,
		update = true }
	local driver = setmetatable({
		env = env,
		G = G,
		template = marker_template,
		widget = widget,
		content = widget.content,
		marker = marker,
		health = health,
		health_extension = health_extension,
		features = features,
		unit = unit,
		t = 0,
	}, Driver)

	-- During its own init the health extension isn't registered yet, so a fresh enemy's marker
	-- sees none; one created later (a resync) sees it.
	if options.damage then
		env.units[unit].health_system = health_extension
	end

	marker_template.on_enter(widget, marker, marker_template)
	env.units[unit].health_system = health_extension

	return driver
end

function Driver:update(dt)
	self.t = self.t + dt

	local ui_renderer = { dt = dt, scale = 1, inverse_scale = 1 }

	self.template.update_function(nil, ui_renderer, self.widget, self.marker, self.template, dt, self.t)
end

function Driver:frames(count, dt)
	for _ = 1, count do
		self:update(dt)
	end
end

-- Time passes without updates, as while the HUD hides the world markers.
function Driver:skip(seconds)
	self.t = self.t + seconds
end

function Driver:damage(amount)
	self.health.damage = self.health.damage + amount
end

-- Health comes back (Havoc heals, the daemonhost mutator); damage does not go below 0.
function Driver:heal(amount)
	self.health.damage = math.max(0, self.health.damage - amount)
end

-- The shield's current health; nil makes the read invalid (no game object field).
function Driver:set_shield(health)
	self.env.game_objects[GAME_OBJECT_ID].shield_health = health
end

-- The enemy dies: its health reaches 0 and it leaves HEALTH_ALIVE.
function Driver:kill()
	self.health.damage = self.health.max
	self.health.alive = false
	self.G.HEALTH_ALIVE[self.unit] = nil
end

return Driver
