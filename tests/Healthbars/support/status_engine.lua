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

local Engine = {}

Engine.__index = Engine

Engine.STATUS_PATH = "Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua"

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

	engine.Status = Status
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
