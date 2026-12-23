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
--   damage_profiles = another DamageProfileTemplates for the renewing hits (default: the game module
--                stand-in's)
--   blessing_data = another Renewals.init blessing_data (default: Engine.BLESSINGS as the game's three
--                tables, counted in engine.blessing_loads)
--
-- An attacker (a report's, Engine:note) is a table that stands for its unit: { talents = { [buff template]
-- = tier }, components = { slot_primary = { num_special_charges = n }, weapon_action = {
-- special_active_at_start = flag } } }. It has a talent extension when it has `talents` and a unit data
-- extension when it has `components`, a player's; with `enemy` = true a minion's, which knows no
-- components (minion_unit_data_extension.lua) but its breed, with `elite` = true an elite's. `rules` =
-- { [special rule] = true } are its talents'. `items` = { [slot name] = item } is its loadout, the
-- inventory component's wielded_slot the one in hand (Engine.wielding, Engine.item). `companions` =
-- { { buffs = { [buff template] = stacks } } } are its companions' units (one without `buffs` is gone);
-- without it the player has none. `buffs`, likewise, are the own player's: without it a player is a
-- teammate, of whose buffs a client is told nothing. An enemy's `buffs` every client knows.

local Engine = {}

Engine.__index = Engine

Engine.STATUS_PATH = "Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua"
Engine.RENEWALS_PATH = "Healthbars/scripts/mods/Healthbars/HealthbarsRenewals.lua"

-- Blessings by a short name: { the trait's template, which its buff template is named after but for a
-- parent's suffix, the source it applies, the buff template's own maximum, the trait's by tier }. The
-- game's (test_audit.lua holds every one of the game against the rules).
Engine.BLESSINGS = {
	skull = { "combataxe_p3_staggered_targets_receive_increased_damage_debuff",
		"increase_damage_received_while_staggered", 31 },
	thunder = { "crowbar_p1_staggered_targets_receive_increased_stagger_debuff",
		"increase_impact_received_while_staggered", 31 },
	rend = { "combataxe_p1_targets_receive_rending_debuff", "rending_debuff", 31 },
	rend_ranged = { "bolter_p1_targets_receive_rending_debuff", "rending_debuff", 31 },
	rend_charged = { "lasgun_p2_targets_receive_rending_debuff_on_charged_shots", "rending_debuff", 31 },
	rend_weakspot = { "combatknife_p1_stacking_rending_on_weakspot", "rending_debuff", 31, parent = true },
	rend_special = { "powersword_p1_targets_receive_rending_debuff_on_weapon_special_attacks", "rending_debuff", 31 },
	rend_bash = { "ogryn_rippergun_p1_targets_receive_rending_debuff_on_weapon_special", "rending_debuff", 31 },
	rend_crowbar = { "crowbar_p1_targets_receive_rending_debuff_on_weapon_special", "rending_debuff", 31 },
	rend_blast = { "forcestaff_p1_rend_armor_on_aoe_charge", "rending_debuff", 31 },
	rend_flame = { "flamer_p1_burned_targets_receive_rending_debuff", "rending_burn_debuff", 31 },
	rend_maul = { "maul_2h_p1_burned_melee_targets_receive_rending_debuff", "rending_burn_debuff", 20 },
	burn_crit = { "lasgun_p1_burninating_on_crit", "flamer_assault", 10, { 3, 6, 9, 12 } },
	burn_pistol = { "phosphor_pistol_p1_burninating_on_crit", "flamer_assault", 10, { 4, 9, 12, 15 } },
	warp_staff = { "forcestaff_p1_warp_burninating_on_crits", "warp_fire", 6 },
	warp_sword = { "forcesword_p1_warp_burninating_on_crit", "warp_fire", 6, { 3, 6, 9, 12 } },
	-- The combat sword p4's names its two buffs and their maxima by lists.
	rend_listed = { "combatsword_p4_targets_receive_holy_dot_and_rending_debuff_on_weakspot_hit",
		{ "holy", "rending_debuff" }, { 31, 31 } },
	-- A blessing of something else, which makes the enemy bleed, and one of a buff that no hit renews.
	other = { "bolter_p1_bleed_on_ranged", "bleed", 31 },
	unrelated = { "combatsword_p4_holy_on_hit", "holy", 31 },
}

-- A weapon with the blessings `...` (names of Engine.BLESSINGS, or { name, tier }; tier 4), as a player's
-- loadout holds it.
function Engine.item(...)
	local traits = {}

	for i = 1, select("#", ...) do
		local blessing = select(i, ...)

		if type(blessing) == "string" then
			blessing = { blessing, 4 }
		end

		traits[i] = { id = "content/items/traits/" .. blessing[1], rarity = blessing[2] }
	end

	return { name = "weapon", traits = traits }
end

-- A player with the weapon `item` in hand in `slot_name` (default the melee one) and `other` in the other
-- slot; `active`: the melee weapon's special is on.
function Engine.wielding(item, slot_name, other, active)
	slot_name = slot_name or "slot_primary"

	return { talents = {}, components = { inventory = { wielded_slot = slot_name },
		slot_primary = { num_special_charges = 0, special_active = active == true } },
		items = { [slot_name] = item, [slot_name == "slot_primary" and "slot_secondary" or "slot_primary"] = other } }
end

-- Engine.BLESSINGS as WeaponTraitTemplates and MasterItems, beside `buff_templates`.
local function blessing_data(buff_templates)
	local traits, items, buffs = {}, {}, {}

	for name, template in pairs(buff_templates) do
		buffs[name] = template
	end

	for name, blessing in pairs(Engine.BLESSINGS) do
		local trait = "weapon_trait_bespoke_" .. blessing[1]
		local buff = trait .. (blessing.parent and "_parent" or "")
		local tiers = {}

		for tier = 1, 4 do
			tiers[tier] = blessing[4] and { target_buff_data = { max_stacks = blessing[4][tier] } } or {}
		end

		traits[trait] = { buffs = { [buff] = tiers } }
		buffs[buff] = { target_buff_data = { internal_buff_name = blessing[2], max_stacks = blessing[3] } }
		items["content/items/traits/" .. name] = { trait = trait }
	end

	return traits, { get_cached = function()
		return items
	end }, buffs
end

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

-- An attacker's extension as the game's answer: PlayerHuskTalentExtension.buff_template_tier and
-- has_special_rule (player_husk_talent_extension.lua:74-76, 99-103), PlayerHuskVisualLoadoutExtension.
-- item_from_slot (player_husk_visual_loadout_extension.lua:310-315) and
-- PlayerHuskDataExtension.read_component, whose components raise for a field they do not have
-- (player_husk_data_extension.lua:207-211, 247-250);
-- CompanionSpawnerExtension.companion_units (companion_spawner_extension.lua:295-297) and
-- BuffExtensionBase.current_stacks and has_buff_using_buff_template (buff_extension_base.lua:659-663, 818-831),
-- of which a teammate's raises for the first and lacks the second (player_husk_buff_extension.lua:108-110).
local COMPONENT_FIELDS = { __index = function(_, field)
	error("status_engine: the component has no field " .. tostring(field), 2)
end }

local function attacker_extension(attacker, system)
	if system == "talent_system" and attacker.talents then
		return {
			buff_template_tier = function(_, name)
				return attacker.talents[name]
			end,
			has_special_rule = function(_, name)
				return attacker.rules and attacker.rules[name]
			end,
		}
	elseif system == "visual_loadout_system" and attacker.items then
		return {
			item_from_slot = function(_, slot_name)
				return attacker.items[slot_name]
			end,
		}
	elseif system == "unit_data_system" and attacker.enemy then
		local breed = { tags = { elite = attacker.elite } }

		return {
			breed = function()
				return breed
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
			has_buff_using_buff_template = function(_, name)
				return attacker.buffs[name] ~= nil
			end,
		}
	elseif system == "buff_system" and attacker.talents then
		return {
			current_stacks = function()
				error("status_engine: current_stacks can only be called on server", 2)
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
		if v == Parity.UNSET then
			v = nil
		end

		settings[k] = v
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
		blessing_loads = 0,
		asked = 0,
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

	-- Each attacker's extensions are made once, as the game's; engine.asked counts the questions for one.
	local extensions = setmetatable({}, { __mode = "k" })

	function engine.has_extension(attacker, system)
		engine.asked = engine.asked + 1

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
		blessing_data = options.blessing_data or function()
			engine.blessing_loads = engine.blessing_loads + 1

			return blessing_data(buff_templates or {})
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
		renewals = Renewals,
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
	if value == self.UNSET then
		value = nil
	end

	self.env.settings[id] = value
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
-- type = its attack type or nil, attacker = its attacker (above) or nil, crit, weakspot, enemy = the unit
-- hit (a table as an attacker's; default: `st` stands for it) }. `st` false: an enemy without a state.
function Engine:note(st, report, t)
	self.Renewals.note(st, { damage_profile = self.damage_profiles[report.profile], damage = report.damage,
		attack_result = report.result or "damaged", attack_type = report.type, attacking_unit = report.attacker,
		attacked_unit = report.enemy or st, is_critical_strike = report.crit == true, hit_weakspot = report.weakspot == true },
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
