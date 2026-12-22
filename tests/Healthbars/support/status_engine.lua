-- A standalone status engine (HealthbarsStatus.lua) for unit tests: loaded in its own environment
-- with the mod's default settings, the fixtures' icons and colours, the BuffSettings stand-in, and a
-- Stagger source the test sets. Settings change through engine:set, which bumps the settings
-- revision the engine is refreshed with, as HealthbarsCore.lua's settings revision does.
--
-- Engine.new(t, options):
--   settings   = settings over the mod's defaults (support/status_parity.lua's UNSET unsets one)
--   full_debug = the Psykhanium's full-debug flag
--   sources    = { path = text } text that runs instead of a file (mutants)
--   registry   = another registry (Status.init's deps.registry)
--   buff_settings = another BuffSettings (default: the fixture's, through the game module stand-in)
--   buff_templates = another BuffTemplates (default: fixtures/buff_templates.lua's, through the game
--              module stand-in); false: none
--   strict     = false: a bad registry entry is logged (engine.logs) instead of raising
--   providers  = Status.init's providers (default: Stagger from engine.stagger_active and
--                engine.stagger_left)
--   clock      = Status.init's time: the gameplay clock (default: the environment's, env.t unless
--                Env:set_gameplay_clock gave it one, as HealthbarsCore.lua gives the mod's engine
--                the game's); false: none (a host's drain is then an estimate). engine.env.t is the
--                time a test's polls run at: set it with the buff extension's (Engine:at)
--   renewals   = other sources with hits for the engine, { SLOT = { [template] = slot }, SLOTS = n,
--                HEARD = { [slot] = true where hits renew it } }
--                (Status.init's renewals; default: HealthbarsRenewals.lua's). Engine.NO_HITS: none, so
--                every source follows the rules for one whose renewals a client never sees
--   damage_profiles = another DamageProfileTemplates for the renewing hits (default: the game module
--                stand-in's)
--
-- An attacker (a report's, Engine:note) is a table that stands for its unit: { talents = { [buff template]
-- = tier }, components = { slot_primary = { num_special_charges = n }, weapon_action = {
-- special_active_at_start = flag } } }. It has a talent extension when it has `talents` and a unit data
-- extension when it has `components`, a player's; with `enemy` = true a minion's, which knows no
-- components (minion_unit_data_extension.lua). `companions` = { { buffs = { [buff template] = stacks } } }
-- are its companions' units (one without `buffs` is gone); without it the player has none.

local Engine = {}

Engine.__index = Engine

Engine.NO_HITS = { SLOT = {}, SLOTS = 0 }
Engine.STATUS_PATH = "Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua"
Engine.RENEWALS_PATH = "Healthbars/scripts/mods/Healthbars/HealthbarsRenewals.lua"

local function merge(base, over)
	local result = {}

	for k, v in pairs(base or {}) do
		result[k] = v
	end

	for k, v in pairs(over or {}) do
		result[k] = v
	end

	return result
end

-- An attacker's extension as the game's answer: PlayerHuskTalentExtension.buff_template_tier
-- (player_husk_talent_extension.lua:74-76) and PlayerHuskDataExtension.read_component, whose
-- components raise for a field they do not have (player_husk_data_extension.lua:207-211, 247-250);
-- CompanionSpawnerExtension.companion_units (companion_spawner_extension.lua:295-297) and
-- BuffExtensionBase.current_stacks (buff_extension_base.lua:659-663).
local COMPONENT_FIELDS = { __index = function(_, field)
	error("status_engine: the component has no field " .. tostring(field), 2)
end }

local function attacker_extension(attacker, system)
	if system == "talent_system" and attacker.talents then
		return {
			buff_template_tier = function(_, name)
				return attacker.talents[name]
			end,
		}
	elseif system == "unit_data_system" and attacker.enemy then
		return {
			breed = function()
				return {}
			end,
		}
	elseif system == "unit_data_system" and attacker.components then
		for _, component in pairs(attacker.components) do
			setmetatable(component, COMPONENT_FIELDS)
		end

		return {
			read_component = function(_, name)
				return attacker.components[name]
			end,
		}
	elseif system == "companion_spawner_system" and not attacker.enemy and attacker.talents then
		local companions = attacker.companions or {}

		return {
			companion_units = function()
				return companions
			end,
		}
	elseif system == "buff_system" and attacker.buffs then
		return {
			current_stacks = function(_, name)
				return attacker.buffs[name] or 0
			end,
		}
	end

	return nil
end

function Engine.new(t, options)
	options = options or {}

	local Parity = dofile(t.root .. "tests/Healthbars/support/status_parity.lua")
	local settings = merge(Parity.defaults(t), {})

	for k, v in pairs(options.settings or {}) do
		settings[k] = v ~= Parity.UNSET and v or nil
	end

	local env = t.Env.new({ settings = settings, sources = options.sources })
	local colors = dofile(t.root .. "tests/Healthbars/fixtures/status_colors.lua")
	local engine = setmetatable({
		t = t,
		env = env,
		mod = env.mod,
		colors = colors,
		fixture = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua"),
		Fake = dofile(t.root .. "tests/Healthbars/support/fake_buff_extension.lua"),
		BREEDS = Parity.BREEDS,
		UNSET = Parity.UNSET,
		revision = 1,
		full_debug = options.full_debug == true,
		logs = {},
		stagger_active = false,
		stagger_left = nil,
		stagger_calls = 0,
	}, Engine)

	env.mod.textures = colors.textures
	env.mod.colors = colors.colors(settings.warpfire_color_option, settings.sanctification_color_option)

	local Status = env:load(Engine.STATUS_PATH)
	local Renewals = env:load(Engine.RENEWALS_PATH)
	local buff_templates = options.buff_templates

	if buff_templates == nil then
		buff_templates = env.G.require("scripts/settings/buff/buff_templates")
	elseif buff_templates == false then
		buff_templates = nil
	end

	local clock = options.clock

	if clock == nil then
		clock = function()
			return env:gameplay_time()
		end
	end

	engine.Status, engine.Renewals = Status, Renewals
	-- The slots of options.renewals (nil: the mod's own), for the reference model.
	engine.own_slots = options.renewals and options.renewals.SLOT

	-- Each attacker's extensions are made once, as the game's.
	local extensions = setmetatable({}, { __mode = "k" })

	function engine.has_extension(attacker, system)
		if type(attacker) ~= "table" then
			return nil
		end

		local own = extensions[attacker]

		if not own then
			own = {}
			extensions[attacker] = own
		end

		if own[system] == nil then
			own[system] = attacker_extension(attacker, system) or false
		end

		return own[system] or nil
	end

	engine.damage_profiles = options.damage_profiles or
		env.G.require("scripts/settings/damage/damage_profile_templates")
	Renewals.init({
		damage_profiles = function()
			return engine.damage_profiles
		end,
		has_extension = engine.has_extension,
		log = function(message)
			engine.logs[#engine.logs + 1] = message
		end,
	})
	Status.init({
		setting = function(id)
			return env.mod:get(id)
		end,
		mod = env.mod,
		buff_settings = options.buff_settings or env.G.require("scripts/settings/buff/buff_settings"),
		buff_templates = buff_templates,
		providers = options.providers or {
			stagger = function()
				engine.stagger_calls = engine.stagger_calls + 1

				return engine.stagger_active, engine.stagger_left
			end,
		},
		log = function(message)
			engine.logs[#engine.logs + 1] = message
		end,
		strict = options.strict ~= false,
		registry = options.registry,
		time = clock or nil,
		renewals = options.renewals or Renewals,
	})

	-- Entry index by id.
	engine.index = {}

	for i = 1, Status.COUNT do
		engine.index[Status.IDS[i]] = i
	end

	return engine
end

-- A setting changes: its value, a new revision and new colours (refresh_colors), as Healthbars.lua
-- does. UNSET unsets it.
function Engine:set(id, value)
	self.env.settings[id] = value ~= self.UNSET and value or nil
	self.revision = self.revision + 1
	self.mod.colors = self.colors.colors(self.env.settings.warpfire_color_option,
		self.env.settings.sanctification_color_option)
end

function Engine:refresh()
	self.Status.refresh(self.revision, self.full_debug)
end

-- The time now: the environment's (the gameplay clock's) and the buff extensions' updates (each
-- `fake` given), as a frame's buff update and HUD update share it.
function Engine:at(t, ...)
	self.env.t = t

	for i = 1, select("#", ...) do
		select(i, ...):update(t)
	end
end

-- A buff extension (support/fake_buff_extension.lua) with `options` (variant, hide_fields, ...).
function Engine:fake(options)
	return self.Fake.new(merge(options, { templates = self.fixture.templates }))
end

function Engine:state(breed, timer)
	return self.Status.new_state(breed == nil and self.BREEDS.executor or breed or nil, timer or 0)
end

-- One poll of `st` on `fake` for `combo` (default both categories), after a refresh.
function Engine:poll(st, fake, combo)
	self:refresh()

	return self.Status.poll(st, fake, "unit", combo or 3)
end

-- One attack report on the enemy of state `st` at gameplay time `t` (default: now), as the ring poll
-- notes it (HealthbarsRecords.lua): `report` = { profile = a damage profile's name, damage, result,
-- type = its attack type or nil, attacker = its attacker (above) or nil }.
function Engine:note(st, report, t)
	self.Renewals.note(st, { damage_profile = self.damage_profiles[report.profile], damage = report.damage,
		attack_result = report.result or "damaged", attack_type = report.type, attacking_unit = report.attacker },
		t or self.env.t)
end

-- The ids of the active entries, in list order.
function Engine:active(st)
	local ids = {}

	for k = 1, st.n do
		ids[k] = self.Status.IDS[st.list[k]]
	end

	return ids
end

-- What entry `id` presents, copied (Status.present's record is shared).
function Engine:present(st, id)
	self:refresh()

	local P = self.Status.present(st, self.index[id])

	return {
		text = P.text,
		color = P.color,
		icon = P.icon,
		font_size = P.font_size,
		centered = P.centered,
		text_color = P.text_color,
	}
end

return Engine
