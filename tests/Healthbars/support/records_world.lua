-- A small game for HealthbarsRecords.lua: enemies with host or client health extensions, the
-- unit_died event, AttackReportManager's ring, shields and a frame loop. It loads the real
-- HealthbarMarker.lua template and the game's own HudHealthBarLogic, so a test that uses it needs a
-- copy of the game's source (t.need_game_source), unless it asks for the logic's stand-in.
--
-- The extensions follow the game's: the host's getters return Lua fields
-- (scripts/extension_systems/health/health_extension.lua:49-104), a client's read the unit's game
-- object (husk_health_extension.lua:6-11, 57-83). Every getter raises an error once HEALTH_ALIVE no
-- longer holds the unit or the extension was removed, so a read after death or removal fails the
-- test.

local World = {}
World.__index = World

local MOD_DIR = "Healthbars/scripts/mods/Healthbars/"
local HEALTH_BAR_LOGIC = "scripts/ui/hud/elements/hud_health_bar_logic"
local RING_SIZE = 2048

local BREED = {
	name = "renegade_berzerker",
	display_name = "loc_breed_display_name_renegade_berzerker",
	tags = { minion = true, elite = true },
	hit_zone_weakspot_types = {},
}

-- The breed every spawn gets unless it names another (options.breed).
World.BREED = BREED

-- options:
--   is_server  = boolean (default true)
--   settings   = { setting_id = value }
--   features   = { ... } overrides of the breed's features
--   los_policy = "settle" | "fade"
--   ring       = false for a manager without the ring fields
--   logic      = "game" (default) | "stand_in": support/game_modules.lua's HudHealthBarLogic, whose
--                fractions follow the health at once and need no copy of the game's source
function World.new(t, options)
	options = options or {}

	local game_logic = options.logic ~= "stand_in"

	if game_logic then
		t.need_game_source()
	end

	local env = t.Env.new({ settings = options.settings or {}, game_modules = game_logic and { HEALTH_BAR_LOGIC } or nil })
	local G = env.G

	env.mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")

	local template = env:load(MOD_DIR .. "HealthbarMarker.lua")
	local Records = env:load(MOD_DIR .. "HealthbarsRecords.lua")
	local features = {
		enabled = true,
		show_healthbar = true,
		show_damage_numbers = false,
		show_dps = true,
		show_info_label = false,
		info_label_content = "armour_type",
		show_dots = false,
		show_debuffs = false,
	}

	for k, v in pairs(options.features or {}) do
		features[k] = v
	end

	local world = setmetatable({
		t = 0,
		env = env,
		G = G,
		template = template,
		Records = Records,
		features = features,
		is_server = options.is_server ~= false,
		cfg = {},
		dev = {},
		units = {},
		next_id = 0,
		player = "player",
		warnings = {},
		game_object_ids = {},
		-- Engine reads, by kind (game-object fields on a client).
		reads = { damage_taken = 0, max_health = 0, field = 0 },
	}, World)

	-- Each entry has room for every field a report writes, as the game's Script.new_map(11) gives it
	-- (attack_report_manager.lua:38-54), so writing a report allocates nothing here either.
	local ring = {}

	for i = 1, RING_SIZE do
		local entry = G.table.new(0, 11)

		entry.hit_weakspot = false
		entry.damage = 0
		entry.attack_type = "melee"
		ring[i] = entry
	end

	world.ring = ring
	world.attack_report = options.ring == false and {} or { _ring_buffer = ring, _write_index = 1 }
	world.parent = {
		player_unit = function()
			return world.player
		end,
	}
	world.session_manager = {
		game_session = function()
			return "game_session"
		end,
	}
	world.unit_spawner = {
		game_object_id = function(_, unit)
			return world.game_object_ids[unit]
		end,
	}

	local game_object_field = G.GameSession.game_object_field

	world.deps = {
		HudHealthBarLogic = G.require(HEALTH_BAR_LOGIC),
		template = template,
		cfg = world.cfg,
		dev = world.dev,
		has_extension = G.ScriptUnit.has_extension,
		game_object_field = function(session, id, field)
			world.reads.field = world.reads.field + 1

			return game_object_field(session, id, field)
		end,
		new_array = function(n)
			return G.table.new(n, 0)
		end,
		new_map = function(n)
			return G.table.new(0, n)
		end,
		warning = function(text)
			world.warnings[#world.warnings + 1] = text
		end,
		los_policy = options.los_policy,
	}

	Records.read_settings(world.cfg, env.mod)
	world.st = Records.new(world.deps)
	world:attach()

	return world
end

-- A HUD is created: the records start tracking (the runtime's attach).
function World:attach()
	self.Records.bind(self.st, self.is_server, self.session_manager, self.unit_spawner, self.attack_report)
end

-- The HUD is destroyed.
function World:detach()
	self.Records.wipe(self.st)
end

-- A setting changed: the settings snapshot is read again.
function World:set(setting_id, value)
	self.env.settings[setting_id] = value
	self.Records.read_settings(self.cfg, self.env.mod)
end

local function make_extension(world, unit, health)
	local G = world.G

	local function check(name)
		if not G.HEALTH_ALIVE[unit] or world.env.units[unit] == nil or
			world.env.units[unit].health_system ~= health.extension then
			error("health getter " .. name .. " called after HEALTH_ALIVE or the extension went", 3)
		end
	end

	local extension = {
		damage_taken = function()
			check("damage_taken")

			if not world.is_server then
				world.reads.damage_taken = world.reads.damage_taken + 1
			end

			return health.damage
		end,
		max_health = function()
			check("max_health")

			if not world.is_server then
				world.reads.max_health = world.reads.max_health + 1
			end

			return health.max
		end,
		is_alive = function()
			return not health.dead
		end,
	}

	health.extension = extension

	return extension
end

-- Spawns an enemy and runs the health extension's init hook (Records.spawn). Options: max (1000),
-- damage (before the hook), shield = { health, max }, features (a table), breed (World.BREED),
-- no_hook, seed_now (the unit is tracked as the attach scan and the resync track it: read at once).
function World:spawn(options)
	options = options or {}

	self.next_id = self.next_id + 1

	local unit = options.unit or ("enemy_" .. self.next_id)
	local G = self.G
	local health = { max = options.max or 1000, damage = options.damage or 0, dead = false }
	local extension = make_extension(self, unit, health)
	local breed = options.breed or BREED
	local unit_data = {
		owned = false,
		breed = function()
			return breed
		end,
		is_owned_by_death_manager = function(self_)
			return self_.owned
		end,
	}

	self.env.units[unit] = { unit_data_system = unit_data, health_system = extension }
	self.units[unit] = { health = health, extension = extension, unit_data = unit_data, breed = breed }
	G.ALIVE[unit] = 1
	G.HEALTH_ALIVE[unit] = true

	if options.shield then
		self.env.units[unit].shield_system = {}
		self.game_object_ids[unit] = 100 + self.next_id
		self.env.game_objects[100 + self.next_id] = {
			shield_health = options.shield[1],
			shield_max_health = options.shield[2],
		}
	end

	if not options.no_hook then
		self.Records.spawn(self.st, unit, extension, options.features or self.features, options.seed_now == true,
			breed)
	end

	return unit
end

function World:health(unit)
	return self.units[unit].health
end

function World:breed(unit)
	return self.units[unit].breed
end

function World:entry(unit)
	return self.Records.entry(self.st, unit)
end

-- Writes one attack report into the ring, as AttackReportManager.add_attack_result does
-- (attack_report_manager.lua:96-145).
function World:report(unit, options)
	options = options or {}

	local manager = self.attack_report
	local index = manager._write_index
	local entry = self.ring[index]

	entry.attacked_unit = unit
	entry.attacking_unit = options.attacker or "teammate"
	entry.attack_type = options.attack_type or "melee"
	entry.attack_result = options.result or "damaged"
	entry.hit_weakspot = options.weakspot == true
	entry.is_critical_strike = options.critical == true
	entry.damage = options.damage or 0
	manager._write_index = index % RING_SIZE + 1
end

-- Damage with its report (no_report = true leaves the report out).
function World:hit(unit, amount, options)
	options = options or {}

	local health = self:health(unit)

	-- The host's own counter is not capped at max health (health_extension.lua:75-77, 98-100).
	health.damage = health.damage + amount

	if not options.no_report then
		self:report(unit, { attacker = options.attacker, attack_type = options.attack_type, damage = amount,
			weakspot = options.weakspot, critical = options.critical })
	end
end

function World:heal(unit, amount)
	local health = self:health(unit)

	health.damage = math.max(0, health.damage - amount)
end

function World:set_shield(unit, value)
	self.env.game_objects[self.game_object_ids[unit]].shield_health = value
end

-- The unit dies. The host's kill triggers unit_died and then clears HEALTH_ALIVE
-- (health_extension.lua:232-246); a client's health system does the same when the is_dead field
-- arrives (health_system.lua:71-84). options.strip: a client unit whose health extension goes
-- before the field arrives, owned by the death manager (minion_death_manager.lua:192), with no
-- unit_died.
function World:kill(unit, options)
	options = options or {}

	local info = self.units[unit]
	local G = self.G

	info.health.damage = info.health.max
	info.health.dead = true

	if options.strip then
		info.unit_data.owned = true
		self.env.units[unit].health_system = nil
		G.HEALTH_ALIVE[unit] = nil

		return
	end

	if not options.no_event then
		self.Records.on_unit_died(self.st, unit, self.t)
	end

	G.HEALTH_ALIVE[unit] = nil
end

-- The health extension goes without a death (a despawn_on_death unit or a removal).
function World:remove_extension(unit)
	self.env.units[unit].health_system = nil
	self.G.HEALTH_ALIVE[unit] = nil
end

-- The unit is deleted.
function World:delete(unit)
	self.env.units[unit] = nil
	self.G.ALIVE[unit] = nil
	self.G.HEALTH_ALIVE[unit] = nil
end

-- One frame: the ring, then the records.
function World:frame(dt)
	dt = dt or 1 / 60

	local t = self.t + dt

	self.t = t
	self.Records.poll_ring(self.st, self.attack_report, t, self.parent)
	self.Records.update(self.st, dt, t)
end

function World:frames(count, dt)
	for _ = 1, count do
		self:frame(dt)
	end
end

-- Runs frames until `seconds` passed.
function World:run(seconds, dt)
	dt = dt or 1 / 60

	local stop = self.t + seconds - 1e-9

	while self.t < stop do
		self:frame(dt)
	end
end

-- The invariants of the records, checked from the containers: every entry is in exactly one of the
-- pool, the candidates or the records; by_unit maps exactly the live ones; records are in spawn
-- order; the watch and seed lists and lane B's list hold only candidates; the numbered candidates
-- (design-R2-D1.md 1.5, N1-N4) are candidates with live numbers. options.after_update: the caller
-- checks right after Records.update, with no draw since, when every numbered candidate still has
-- a number (a draw can let its last one expire). Returns the number of live entries.
function World:check_invariants(t, options)
	local st = self.st
	local Records = self.Records
	local seen = {}
	local live = 0
	local after_update = options and options.after_update == true

	for i = 1, st.n_pool do
		local e = st.pool[i]

		t.ok(not seen[e], "an entry is twice in the pool")
		seen[e] = "pool"
		t.eq(e.state, Records.FREE, "pool entry state")
		t.eq(e.unit, false, "a pooled entry keeps no unit")
		t.eq(e.ni, 0, "a pooled entry is not a numbered candidate")
	end

	for i = 1, st.n_cands do
		local e = st.cands[i]

		t.ok(not seen[e], "a candidate is also elsewhere")
		seen[e] = "cand"
		t.eq(e.state, Records.CAND, "candidate state")
		t.eq(e.ci, i, "candidate index")
		t.eq(st.by_unit[e.unit], e, "by_unit of a candidate")
		-- N2: a candidate with numbers is a numbered candidate.
		t.ok(e.n_num == 0 or e.ni > 0, "a candidate with numbers is in numc")
		live = live + 1
	end

	local last_seq = -1

	for i = 1, st.n_recs do
		local e = st.recs[i]

		t.ok(not seen[e], "a record is also elsewhere")
		seen[e] = "rec"
		t.eq(e.state, Records.REC, "record state")
		t.eq(e.ri, i, "record index")
		t.eq(st.by_unit[e.unit], e, "by_unit of a record")
		t.ok(e.seq > last_seq, "records are in seq order")
		t.eq(e.ni, 0, "a record is not a numbered candidate")
		last_seq = e.seq
		live = live + 1
	end

	local mapped = 0

	for unit, e in pairs(st.by_unit) do
		mapped = mapped + 1
		t.eq(e.unit, unit, "by_unit maps the entry's own unit")
		t.ok(seen[e] == "cand" or seen[e] == "rec", "by_unit maps a live entry")
	end

	t.eq(mapped, live, "by_unit holds exactly the live entries")

	for i = 1, st.n_watch do
		local e = st.watch[i]

		t.eq(e.wi, i, "watch index")
		t.eq(seen[e], "cand", "only candidates are watched")
	end

	for i = 1, st.n_seed do
		local e = st.seed[i]

		t.eq(e.si, i, "seed index")
		t.eq(seen[e], "cand", "only candidates wait for a seed")
		t.eq(e.seeded, false, "a seeded entry left the seed list")
	end

	-- The numbered candidates: N1 (a candidate, listed once at its index), N3 (not dying, its
	-- post-kill texts not hidden), N4 (transparent) and, right after an update, N2's other half
	-- (it has a number).
	local numbered = {}

	for i = 1, st.n_numc do
		local e = st.numc[i]

		t.ok(not numbered[e], "a numbered candidate is listed once")
		numbered[e] = true
		t.eq(e.ni, i, "numc index")
		t.eq(seen[e], "cand", "only candidates are numbered candidates")
		t.eq(e.dying, false, "a numbered candidate is not dying")
		t.eq(e.pk_visible, true, "a numbered candidate's texts are not hidden")
		t.eq(e.vis, 0, "a numbered candidate is transparent")
		t.eq(e.alpha, 0, "a numbered candidate's alpha")

		if after_update then
			t.ok(e.n_num > 0, "a numbered candidate has a number after the update")
		end
	end

	t.ok(st.cands[st.n_cands + 1] == nil and st.recs[st.n_recs + 1] == nil and st.numc[st.n_numc + 1] == nil,
		"no entry past the counts")

	-- Lane B's list holds every candidate once, linked both ways.
	local listed, prev = 0, false
	local e = st.lb_head

	while e do
		listed = listed + 1
		t.eq(seen[e], "cand", "only candidates are in lane B's list")
		t.eq(e.lb_prev, prev, "lane B's list links back")
		t.ok(listed <= st.n_cands, "lane B's list has no loop")
		prev = e
		e = e.lb_next
	end

	t.eq(st.lb_tail, prev, "lane B's list tail")
	t.eq(listed, st.n_cands, "lane B's list holds every candidate")

	return live
end

return World
