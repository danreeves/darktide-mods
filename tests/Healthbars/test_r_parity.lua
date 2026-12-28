-- The twin driver: one scripted fight runs through the world-marker template of 998ccc2's marker
-- file, frozen (fixtures/legacy/HealthbarMarker_998ccc2.lua, the last with the template;
-- support/marker_driver.lua: on_enter and update_function on a widget built from the template's
-- own definition) and through HealthbarsRecords.lua, with the game's own HudHealthBarLogic on both
-- sides. Path R takes the marker's template and status engine, so both sides read the same
-- constants (test_load checks that the mod's core exports the frozen copy's). Every frame it
-- compares what the marker would draw with what the record says: alpha, the visibility, fade,
-- post-kill, DPS and removal timers, the damage and line of sight, and for every bar pass (fill,
-- ghost, background, end cap, shield) whether it is drawn and where. HealthbarMarker.lua below is
-- that frozen copy.
--
-- Two rules are Path R's own, and the marker runs with both put into its text in memory
-- (support/oracle_corrections.lua's MARKER_LIST). While the 5 s window is open the healthbar shows in
-- full, and it fades only once nothing keeps it any more; the marker faded under an open window too,
-- after its last indicator's end and on through a hit, and then jumped back. And damage numbers count
-- down out of view as well, where the marker's stood still. Some tests run the marker without a
-- correction, and show that it is needed and that a healthbar goes in the same frame either way.
--
-- Both sides get the same health, shield, line of sight, deaths and frame times (dt between
-- 1/144 and 1/30 s, seeded). Hits come with attack reports through a ring like
-- AttackReportManager's; heals come without one. The host reads records every frame, as the
-- marker does. Line of sight uses the "fade" policy (a pending ray counts as clear), which is the
-- markers' behaviour for a marker whose first ray just went out; ray results reach both sides only
-- while the record could show (window open, bar on), as HealthbarsSight only casts for those.
--
-- Numbers are compared bit for bit. The difference by design is tested apart: a candidate killed
-- with nothing to show is released, where the marker still shows the dead bar for two frames.
--
-- The texts too: after the update, the marker's logic pass runs as the world-marker element's draw
-- runs it (support/marker_driver.lua's draw_logic), and Path R's own draw (HealthbarsDraw.lua, with
-- support/draw_stubs.lua's engine stand-ins) runs over the records and the numbered candidates, so
-- whether a number is drawn or only counts down is each side's own decision. Numbers stand still in a
-- frame that draws nothing at all (Twin:without_draw) and while the HUD is hidden. The enemy stands
-- 5 m ahead of the camera, on the screen's centre at a distance fade of 1, or 5 m behind it while
-- off screen (the marker's marker.draw false). Every frame the number lists are compared field by
-- field, num_next against add_on_next_number, and every text drawn, damage numbers, DPS reports and
-- info labels, in order (text, font size, position, colour). The host's numbers take their colours,
-- and its armour labels their zone, from the health extension's last hit; a client's numbers
-- (client = true) take theirs from the attack reports, which feed the marker's caches through a copy
-- of 998ccc2's hook (support/client_hook.lua) and Path R's through the ring, and its labels never
-- name a zone; there every health change comes with its report in the same frame. The enemy's
-- breed has flak armour, super armour on the head, and a name, all localized.
--
-- The DoT and debuff indicators (R3): with a buff extension both sides poll them through the
-- template's status engine. Every frame the twin compares the record's status state and slot cache
-- with the marker's, and whether an indicator is active and was (has_active_debuff,
-- _had_active_debuff), which keep the marker's widget visible as they keep the record.

local MOD_DIR = "Healthbars/scripts/mods/Healthbars/"
local HEALTH_BAR_LOGIC = "scripts/ui/hud/elements/hud_health_bar_logic"
local MARKER_PATH = "tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua"
local RING_SIZE = 2048
-- The enemy's breed: flak armour, a weak spot and super armour on the head; and what Localize
-- gives for its name and armour types (the info label).
local BREED = {
	name = "renegade_berzerker",
	display_name = "loc_breed_display_name_renegade_berzerker",
	tags = { minion = true, elite = true },
	hit_zone_weakspot_types = { head = "headshot" },
	armor_type = "armored",
	hitzone_armor_override = { head = "super_armor" },
}
local LOCALIZE = {
	loc_weapon_stats_display_armored = "Flak Armour",
	loc_weapon_stats_display_super_armor = "Carapace",
	loc_breed_display_name_renegade_berzerker = "Scab Rager",
}
-- The font manager's data for the texts' font.
local FONT_DATA = { path = { "content/ui/fonts/proxima_nova_bold" }, render_flags = 3 }
-- The enemy's root 5 m ahead of the camera (at (0, 0, 2), looking along +y): its anchor, 1.6 + 0.4 m
-- up, is at the camera's height, so its pixel is the screen's centre. Off the screen it stands 5 m
-- behind the camera, or 15 m to its right and 10 m ahead: within reach and in front, so it is
-- projected, but right of the screen.
local AHEAD, BEHIND = 5, -5
local SIDE_X, SIDE_Y = 15, 10
local PIXEL_X, PIXEL_Y = 960, 540

local Twin = {}
Twin.__index = Twin

-- The marker file's text with its intended differences but `skip` (support/oracle_corrections.lua), made once each.
local marker_texts = {}

local function marker_text(t, skip)
	local key = skip or ""

	if not marker_texts[key] then
		marker_texts[key] = dofile(t.root .. "tests/Healthbars/support/oracle_corrections.lua").marker_text(t, skip)
	end

	return marker_texts[key]
end

-- Path R's own poll phases: a counter with the status engine's formula and schedule switch
-- (HealthbarsStatus.lua's Status.next_phase). Path R updates before the marker in a twin frame, so on
-- the engine's one counter the record would take the k-th phase and the marker the next; with its own,
-- both take the k-th. A unit test checks it against Status.next_phase on a fresh load.
local PHASE_STEP = 0.6180339887498949

local function phase_counter(Status)
	local given = 0

	return function()
		if Status.get_schedule() == "legacy" then
			return 0
		end

		local k = given

		given = k + 1

		return k * PHASE_STEP % 1 * Status.POLL_INTERVAL
	end
end

-- options: settings, features, full_debug, shield = { health, max }, seed, client (a client's
-- records and colours), sources (Env.new's: text that runs instead of a mod file), skip_correction (the name of an
-- intended difference that the marker file runs without), breed (default
-- BREED), fake (a buff extension, support/fake_buff_extension.lua, the unit's on both sides; it
-- updates at the start of every frame), mode ("state": only the DoT and debuff indicators' states and
-- slots are compared, not the visibility and the texts, for a twin whose extra markers the draw
-- stand-ins do not place), no_buffs (the unit starts without the fake), damage (taken before the
-- marker exists), max_health, bar_width (the marker's bars this wide, in UI units, instead of 120; Path R
-- keeps the mod's own template and gets the width from its setting alone), apart (no comparison until
-- the test ends it: the marker has the width Path R only gets later), count_blinks (with skip_correction
-- "fade_after_window": the frames in which the marker faded under an open window are counted in twin.blinks and
-- checked by Twin:blinked, all others compared as ever).
-- The records poll the indicators and keep records visible through them, as the runtime's do (polls_status,
-- draws_status).
local function new_twin(t, options)
	t.need_game_source()

	local Driver = dofile(t.root .. "tests/Healthbars/support/marker_driver.lua")
	local sources = { [MARKER_PATH] = marker_text(t, options.skip_correction) }

	for path, text in pairs(options.sources or {}) do
		t.ok(path ~= MARKER_PATH, "a test's own marker text would lack the corrections")
		sources[path] = text
	end

	local d = Driver.new(t, {
		settings = options.settings,
		features = options.features,
		shield = options.shield,
		max_health = options.max_health or 1500,
		damage = options.damage,
		game_modules = { HEALTH_BAR_LOGIC },
		breed = options.breed or BREED,
		sources = sources,
		bar_width = options.bar_width,
		localize = LOCALIZE,
		buff_extension = not options.no_buffs and options.fake or nil,
		full_debug = options.full_debug,
	})
	local env, G = d.env, d.G

	-- 998ccc2's marker file gives its engine no clock; the mod's (HealthbarsCore.lua) gives the
	-- gameplay clock, which a host's drain in Time (s) reads. The records run the same engine
	-- (template.get_status), so both sides read it.
	d.module.get_status().set_clock(function()
		return G.Managers.time:time("gameplay")
	end)

	-- The damage numbers' named colours, as the game's Color has them.
	env.colors.yellow = { 255, 255, 0 }
	env.colors.orange = { 255, 165, 0 }

	-- The Psykhanium's full debug display also polls the status icons, which need a buff
	-- extension; this enemy carries no buff.
	if options.full_debug and not options.fake then
		env.mod._psykhanium_full_debug_display = true
		env.units[d.unit].buff_system = {
			_buffs = {},
			buffs = function()
				return {}
			end,
			has_keyword = function()
				return false
			end,
			has_any_keyword = function()
				return false
			end,
			current_stacks = function()
				return 0
			end,
		}
	end

	local Records = env:load(MOD_DIR .. "HealthbarsRecords.lua")
	local Numbers = env:load(MOD_DIR .. "HealthbarsNumbers.lua")
	local cfg, dev = {}, {}
	-- 998ccc2's marker file knows no renewing hits (HealthbarsRenewals.lua) and gives its engine none, so
	-- the records' note none either; the core's get_status hands them out third.
	local Renewals = env:load(MOD_DIR .. "HealthbarsRenewals.lua")
	local template = setmetatable({
		get_status = function()
			local Status, Layout = d.template.get_status()

			return Status, Layout, Renewals
		end,
	}, { __index = d.template })

	-- With a wider or narrower marker, Path R's template keeps the released bar: its size, bar style and
	-- text style come from the unchanged file.
	if options.bar_width then
		local env_sources = env.sources
		local wide = env_sources[MARKER_PATH]

		env_sources[MARKER_PATH] = nil

		local released = env:load(MARKER_PATH)

		env_sources[MARKER_PATH] = wide
		template.size = released.size
		template.get_bar_style = released.get_bar_style
		template.get_text_style = released.get_text_style
		t.eq(template.get_bar_style().width, 120)
		t.eq(d.template.get_bar_style().width, options.bar_width)
	end

	Records.read_settings(cfg, env.mod)

	local st = Records.new({
		HudHealthBarLogic = G.require(HEALTH_BAR_LOGIC),
		template = template,
		cfg = cfg,
		dev = dev,
		has_extension = G.ScriptUnit.has_extension,
		game_object_field = G.GameSession.game_object_field,
		new_array = function(n)
			return G.table.new(n, 0)
		end,
		new_map = function(n)
			return G.table.new(0, n)
		end,
		los_policy = "fade",
		Numbers = Numbers,
		draws_numbers = true,
		draws_dps = true,
		draws_labels = true,
		Localize = G.Localize,
		polls_status = true,
		draws_status = true,
		next_phase = phase_counter(d.module.get_status()),
	})

	-- Path R's draw, over the same template.
	local Draw = env:load(MOD_DIR .. "HealthbarsDraw.lua")
	local positions = { [d.unit] = { x = 0, y = AHEAD, z = 0, head = true } }
	local stubs = dofile(t.root .. "tests/Healthbars/support/draw_stubs.lua").new(G, positions)

	stubs.deps.template = options.bar_width and template or d.module
	stubs.deps.Numbers = Numbers
	stubs.deps.num_pool = st.num_pool
	stubs.deps.span = st.span

	local drawing = Draw.new(stubs.deps)

	Draw.attach_text(drawing, FONT_DATA)

	local ring = {}

	for i = 1, RING_SIZE do
		ring[i] = {}
	end

	local twin = setmetatable({
		t_ = t,
		d = d,
		G = G,
		Records = Records,
		Numbers = Numbers,
		Draw = Draw,
		st = st,
		drawing = drawing,
		stubs = stubs,
		positions = positions,
		renderer = { gui = "hud gui", alpha_multiplier = 1, color_intensity_multiplier = 1 },
		render_settings = { scale = 1, inverse_scale = 1, start_layer = 0 },
		client = options.client == true,
		hook = options.client and dofile(t.root .. "tests/Healthbars/support/client_hook.lua") or false,
		ring = ring,
		manager = { _ring_buffer = ring, _write_index = 1 },
		parent = {
			player_unit = function()
				return "player"
			end,
		},
		rng = options.seed or 1,
		fake = options.fake or false,
		mode = options.mode or "full",
		apart = options.apart == true,
		bar_width = options.bar_width or 120,
		-- The unit left the game: its marker runs no update any more.
		gone = false,
		-- Nothing is drawn in these frames (Twin:without_draw).
		no_draw = false,
		-- What the status comparison covered: frames with a state on both sides, with an indicator,
		-- with slots, due polls of the record, and frames in which the marker had a state and Path R no
		-- entry (I2: Path R let a one-shot kill go; or the marker's last update after its breed went
		-- off, whose entry the revision step let go in that frame). Then what the indicators did to
		-- the visibility: frames with a record visible through an indicator alone (no hit since it
		-- came) and those of them with a label, the last indicator's ends that left the healthbar in full
		-- for its open window (kept) and those that started the fade as the window was over (fades), and
		-- Path R's promotions and windows by a poll (run_status_scenario).
		status = { frames = 0, shown = 0, slots = 0, polls = 0, apart = 0, only = 0, kept = 0, fades = 0, labels = 0,
			promotions = 0, windows = 0 },
		count_blinks = options.count_blinks == true,
		blinks = 0,
		frame_count = 0,
		removed_frame = nil,
		promotions = 0,
		was_record = false,
		hm_visible_frames = 0,
		-- Frames in which each pass was drawn, so a test can show the comparison covered it.
		drawn = { bar = 0, ghost_bar = 0, background = 0, shield_bar = 0, bar_end = 0, hidden_after_kill = 0 },
		-- What the number comparison covered: numbers drawn, by colour and state, frames in which
		-- numbers only counted down, in view or out of it, or stood still (nothing drawn at all), and
		-- frames with a numbered candidate.
		numbers = {
			drawn = 0, crit = 0, weakspot = 0, merged = 0, shrinking = 0, advanced = 0, out_of_view = 0, held = 0, numbered = 0,
			removed = 0, dps = 0, labels = 0, super_armour = 0, names = 0,
		},
	}, Twin)

	twin:read_settings()
	Records.bind(st, not twin.client, G.Managers.state.game_session, G.Managers.state.unit_spawner, twin.manager)
	-- 998ccc2's Healthbars.lua kept the units it gave a marker; its attack-report hook coloured those.
	env.mod._custom_marker_units[d.unit] = true
	-- The health extension's init hook: the marker's on_enter ran in Driver.new without the extension.
	Records.spawn(st, d.unit, d.health_extension, d.features, false, d.breed)

	return twin
end

-- dt between 1/144 and 1/30 s from a seeded generator.
function Twin:next_dt()
	self.rng = self.rng * 16807 % 2147483647

	return 1 / 144 + (1 / 30 - 1 / 144) * (self.rng / 2147483647)
end

function Twin:entry()
	return self.Records.entry(self.st, self.d.unit)
end

-- An attack report with `damage`, `weakspot` and `critical` (all optional), into the ring and, on a
-- client, through the marker's hook (at the driver's time: the hook reads the gameplay time).
function Twin:report(damage, weakspot, critical)
	local manager = self.manager
	local index = manager._write_index
	local entry = self.ring[index]

	entry.attacked_unit = self.d.unit
	entry.attacking_unit = "teammate"
	entry.attack_type = "melee"
	entry.hit_weakspot = weakspot == true
	entry.is_critical_strike = critical == true
	entry.damage = damage or 0
	manager._write_index = index % RING_SIZE + 1

	if self.hook then
		self.hook(self.d.env.mod, self.d.unit, weakspot, damage or 0, critical, self.d.t)
	end
end

-- A hit of `amount`. options: zone (the hit zone; "head" is the weak spot), crit, no_report. On the
-- host the hit sets the health extension's last hit; its report carries the weak spot and the
-- critical flag, which a client's colours come from.
function Twin:hit(amount, options)
	options = options or {}

	self.d:damage(amount)

	if not self.client then
		self.d:set_last_hit("teammate", options.zone, options.crit)
	end

	if not options.no_report then
		self:report(amount, options.zone == "head", options.crit)
	end
end

function Twin:heal(amount)
	self.d:heal(amount)
end

function Twin:shield(value)
	self.d:set_shield(value)
end

-- The host's kill: unit_died, then HEALTH_ALIVE is cleared.
function Twin:kill()
	self.Records.on_unit_died(self.st, self.d.unit, self.d.t)
	self.d:kill()
end

-- A ray result, for both sides, if the record could show (HealthbarsSight casts only for those).
function Twin:ray(blocked)
	local e = self:entry()

	if e and e.state == self.Records.REC and e.vis > 0 and e.bar_on then
		self.d.marker.raycast_result = blocked
		e.los_blocked = blocked
		e.los_t = self.d.t
		e.los_on = true

		return true
	end

	return false
end

local function nil_if_negative(value)
	if value < 0 then
		return nil
	end

	return value
end

-- Pass id in the marker's widget, the record's width field, and the offset fields to compare.
local PASSES = {
	{ "bar", "w_h" },
	{ "ghost_bar", "w_g", "off_g" },
	{ "background", "w_b", "off_b" },
	{ "shield_bar", "w_s" },
}

function Twin:compare()
	local t = self.t_
	local d = self.d
	local e = self:entry()
	local content = d.content
	local widget = d.widget
	local style = widget.style
	local where = string.format("frame %d (t = %.4f)", self.frame_count, d.t)
	local hm_alpha = widget.alpha_multiplier

	if widget.visible then
		self.hm_visible_frames = self.hm_visible_frames + 1
	end

	t.ok(not (widget.visible and style.health_max.visible and style.health_max.size[1] > 0),
		where .. ": the marker's max-health pass has width")

	if not e or e.state ~= self.Records.REC then
		t.eq(hm_alpha, 0, where .. ": marker alpha without a record")
		t.eq(content.visibility_delay, nil, where .. ": marker window without a record")
		t.eq(content.fade_delay, nil, where .. ": marker fade without a record")

		return
	end

	t.eq(e.alpha, hm_alpha, where .. ": alpha")

	if e.window >= 0 then
		t.eq(e.vis, 1, where .. ": in full while the window is open")
		t.eq(e.fade, -1, where .. ": no fade while the window is open")
	end

	t.eq(e.los, content.line_of_sight_progress, where .. ": line of sight")
	t.eq(nil_if_negative(e.window), content.visibility_delay, where .. ": window")
	t.eq(nil_if_negative(e.fade), content.fade_delay, where .. ": fade")
	t.eq(nil_if_negative(e.pk_t), content.post_kill_display_timer, where .. ": post-kill timer")
	t.eq(nil_if_negative(e.dps_t), content.dps_report_timer, where .. ": DPS timer")
	t.eq(e.death_init and e.remove_t or nil, content.remove_timer, where .. ": remove timer")
	t.eq(e.damage, content.damage_taken, where .. ": damage")
	t.eq(e.damage_started, content.damage_has_started == true, where .. ": damage started")

	if e.damage_started then
		t.eq(e.damage_started_t, content.damage_started_t, where .. ": DPS start")
	end

	t.eq(e.remove, d.marker.remove == true, where .. ": remove")
	t.eq(e.pk_visible, content.post_kill_ui_visible ~= false, where .. ": post-kill visible")

	-- Passes: drawn or not, and where.
	local shown = e.alpha > 0 and e.bar_on

	for i = 1, #PASSES do
		local id, width_field, offset_field = PASSES[i][1], PASSES[i][2], PASSES[i][3]
		local s = style[id]
		local hm_width = s.size[1]
		local hm_drawn = widget.visible and s.visible and hm_width > 0
		local width = e[width_field]
		local drawn = shown and width > 0

		t.eq(drawn, hm_drawn, where .. ": " .. id .. " drawn")

		if drawn then
			self.drawn[id] = self.drawn[id] + 1
			t.eq(width, hm_width, where .. ": " .. id .. " width")

			if offset_field then
				t.eq(e[offset_field], s.offset[1], where .. ": " .. id .. " offset")
			end
		end
	end

	t.eq(shown, widget.visible and style.bar_end.visible, where .. ": end cap drawn")

	if e.dying and e.alpha > 0 and not e.pk_visible then
		self.drawn.hidden_after_kill = self.drawn.hidden_after_kill + 1
	end

	if shown then
		self.drawn.bar_end = self.drawn.bar_end + 1
		t.eq(e.off_cap, style.bar_end.offset[1], where .. ": end cap offset")
		t.eq(style.bar.offset[1], -self.bar_width / 2, where .. ": fill offset")
		t.eq(e.fill_x, style.bar.offset[1], where .. ": the record's left end")
		t.eq(e.W, self.bar_width, where .. ": the record's width")
	end
end

-- With the marker's own fade: whether it faded under an open window in this frame, down to the frame in
-- which that fade ended at 0. The record shows the healthbar in full then, on the same window.
function Twin:blinked()
	local t = self.t_
	local e = self:entry()
	local content = self.d.content
	local hm_alpha = self.d.widget.alpha_multiplier

	if not e or e.state ~= self.Records.REC or content.visibility_delay == nil or
		(content.fade_delay == nil and hm_alpha == e.alpha) then
		return false
	end

	local where = string.format("frame %d (t = %.4f)", self.frame_count, self.d.t)

	t.eq(e.window, content.visibility_delay, where .. ": window")
	t.eq(e.vis, 1, where .. ": in full while the window is open")
	t.eq(e.fade, -1, where .. ": no fade while the window is open")
	t.eq(e.alpha, content.line_of_sight_progress, where .. ": alpha")
	t.ok(hm_alpha < e.alpha or e.alpha == 0, where .. ": the marker's fade")
	self.blinks = self.blinks + 1

	return true
end

-- The DoT and debuff indicators (R3), after both sides' updates: the record's status state against
-- the marker's (healthbars_status): its poll timer and due ticks bit for bit, its active indicators
-- in order with their exact values, its signature's and shown counts; and Path R's slot cache against
-- the marker's widget slots (support/overhead_cache.lua), g_n with the cache. A marker with a state
-- and no entry on Path R's side is counted apart (status.apart); the state tests check that count.
local overhead_cache

function Twin:compare_status()
	local t, d = self.t_, self.d
	local e = self:entry()
	local hm = d.marker.healthbars_status
	local counts = self.status
	local where = string.format("frame %d (t = %.4f)", self.frame_count, d.t)

	if not e then
		if hm then
			counts.apart = counts.apart + 1
		end

		self.last_had = false

		return
	end

	-- The indicators' part of the visibility (HealthbarMarker.lua:1651-1670): the marker's
	-- has_active_debuff and _had_active_debuff.
	if self.mode == "full" then
		t.eq(e.g_act, d.content.has_active_debuff == true, where .. ": g_act against has_active_debuff")
		t.eq(e.had, d.marker._had_active_debuff == true, where .. ": had")

		if self.last_had and not e.had and e.state == self.Records.REC and not e.dying then
			if e.window >= 0 then
				counts.kept = counts.kept + 1
			else
				counts.fades = counts.fades + 1
				t.ok(e.vis < 1, where .. ": the fade starts in the frame of the last indicator's end")
			end
		end

		self.last_had = e.had

		if e.state == self.Records.REC and e.vis > 0 and e.g_act and not e.damage_started then
			counts.only = counts.only + 1

			if e.label then
				counts.labels = counts.labels + 1
			end
		end
	end

	local s = e.status

	if not hm then
		t.ok(not s, where .. ": a state of Path R alone")

		return
	end

	t.ok(s, where .. ": the marker's state, none on Path R's side")

	if not s then
		return
	end

	counts.frames = counts.frames + 1

	if s.polls ~= (self.last_polls or -1) then
		counts.polls = counts.polls + 1
	end

	self.last_polls = s.polls

	-- The timer through Records.status_timer: the poll lane keeps it apart while the state is in it.
	t.eq(self.Records.status_timer(self.st, e), hm.timer, where .. ": the state's timer")

	for _, field in ipairs({ "polls", "n", "sig_n", "shown_n" }) do
		t.eq(s[field], hm[field], where .. ": the state's " .. field)
	end

	-- The writer's key of a state whose gate is open: the marker writes under the settings revision
	-- and its label row every update, Path R at the poll or the walk of the same update. A closed
	-- gate's state shows nothing; the marker's write of it only records the key.
	if e.li > 0 then
		t.eq(s.applied_revision, hm.applied_revision, where .. ": the slots' settings revision")
		t.eq(s.applied_label_row, hm.applied_label_row, where .. ": the slots' label row")
	end

	for k = 1, hm.n do
		local i = hm.list[k]

		t.eq(s.list[k], i, where .. ": active indicator " .. k)
		t.eq(s.stacks[i], hm.stacks[i], where .. ": indicator " .. i .. "'s stacks")
		t.eq(s.percent[i], hm.percent[i], where .. ": indicator " .. i .. "'s percent")
		t.eq(s.time[i], hm.time[i], where .. ": indicator " .. i .. "'s time")
	end

	if hm.n > 0 then
		counts.shown = counts.shown + 1
	end

	overhead_cache = overhead_cache or dofile(t.root .. "tests/Healthbars/support/overhead_cache.lua")

	local grid = e.grid
	local problem = overhead_cache.differs(d.widget, grid, self.st.Layout)

	t.ok(not problem, where .. ": the slots: " .. tostring(problem))
	t.eq(e.g_n, grid and grid.n or 0, where .. ": g_n")
	t.eq(e.g_act, hm.n > 0, where .. ": g_act")

	if e.g_n > 0 then
		counts.slots = counts.slots + 1
	end
end

-- One frame of `dt` (a seeded one by default).
function Twin:frame(dt)
	local d = self.d

	dt = dt or self:next_dt()

	local t = d.t + dt
	local Records = self.Records

	-- The gameplay time of this frame for both sides (the Stagger provider reads it), and the buff
	-- extension's update in the game's update, before the HUD's.
	d.env.t = t

	if self.fake then
		self.fake:update(t)
	end

	Records.poll_ring(self.st, self.manager, t, self.parent)
	Records.update(self.st, dt, t)

	if self.gone then
		-- The marker's unit left ALIVE, or the marker was removed: the world-marker element runs no
		-- update of it (hud_element_world_markers.lua:296-330). A removed marker's record went in the
		-- update after the marker's last.
		d.t = t
		self.frame_count = self.frame_count + 1

		if d.marker.remove then
			self.t_.eq(self:entry(), nil, string.format("frame %d: the record of a removed marker", self.frame_count))
		end

		return
	end

	local e = self:entry()
	local is_record = e ~= nil and e.state == Records.REC

	if is_record and not self.was_record then
		self.promotions = self.promotions + 1
	end

	self.was_record = is_record

	-- "fade": the marker's first ray goes out when the record appears, before the marker's update,
	-- as the world-marker element casts before it runs the update functions
	-- (hud_element_world_markers.lua:500-519).
	if is_record and not d.marker.raycast_initialized then
		d.marker.raycast_initialized = true
	end

	d:update(dt)
	-- The health extension's critical flag holds for one render frame.
	d.health.critical = false

	self.frame_count = self.frame_count + 1

	if not self.apart then
		self:compare_status()
	end

	if self.mode == "state" then
		-- The world-marker element drops a removed marker before its next update
		-- (hud_element_world_markers.lua:277, 296-330).
		if d.marker.remove then
			self.gone = true
		end

		return
	end

	-- The draws: Path R's over its records and numbered candidates, the marker's logic pass.
	local stubs = self.stubs

	stubs.draws = {}

	if self.no_draw then
		for i = #d.texts, 1, -1 do
			d.texts[i] = nil
		end
	else
		self.Draw.draw(self.drawing, self.st.recs, self.st.n_recs, stubs.camera, self.renderer, self.render_settings, dt,
			self.st.cfg.text, self.st.numc, self.st.n_numc)
		d:draw_logic(dt, PIXEL_X, PIXEL_Y, 0)
	end

	if not self.apart and not (self.count_blinks and self:blinked()) then
		self:compare()
		self:compare_numbers()
	end

	if d.marker.remove and not self.removed_frame then
		self.removed_frame = self.frame_count
		self.gone = true
	end
end

-- Off the screen for `seconds`: the enemy right of the screen (or with `behind` behind the camera),
-- the marker not drawn (marker.draw is the world-marker element's in-view test,
-- hud_element_world_markers.lua:339-432).
function Twin:go_off_screen(behind)
	local p = self.positions[self.d.unit]

	if behind then
		p.y = BEHIND
	else
		p.x, p.y = SIDE_X, SIDE_Y
	end

	self.d.marker.draw = false
end

function Twin:come_back()
	local p = self.positions[self.d.unit]

	p.x, p.y = 0, AHEAD
	self.d.marker.draw = true
end

function Twin:offscreen(seconds, behind)
	self:go_off_screen(behind)
	self:run(seconds)
	self:come_back()
end

-- `seconds` in which the records are updated and nothing is drawn, as in HealthbarsRuntime.lua while the HUD has no
-- camera: no number counts down. Only so does a number outlive its record's window, fade and quiet second.
function Twin:set_no_draw(on)
	self.no_draw = on
	self.d.marker.hb_no_draw = on or nil
end

function Twin:without_draw(seconds)
	self:set_no_draw(true)
	self:run(seconds)
	self:set_no_draw(false)
end

-- The HUD hides the element for `seconds`: neither side updates or draws, the time goes on.
function Twin:hidden(seconds)
	self.d:skip(seconds)
end

-- The settings snapshot, and from it the numbers' rules and the draw's sizes and colours (increment 18b), as
-- HealthbarsRuntime.lua's refresh_cfg reads them.
function Twin:read_settings()
	local cfg = self.st.cfg

	self.Records.read_settings(cfg, self.d.env.mod)
	self.Numbers.set_rules(cfg.texts)
	self.Draw.set_texts(self.drawing, cfg.texts)
end

-- A setting, a per-enemy feature or full debug changes: the marker reads it at its next update;
-- Healthbars.lua reads the settings snapshot again (refresh_cfg), so the records take it at theirs.
function Twin:set(setting_id, value)
	self.d:set(setting_id, value)
	self:read_settings()
end

function Twin:set_feature(name, value)
	self.d:set_feature(name, value)
	self:read_settings()
end

function Twin:set_full_debug(on)
	self.d:set_full_debug(on)
	self:read_settings()
end

-- The resync after a breed's switch, 998ccc2's on the marker's side: a unit whose marker went gets
-- a new one, read at once (Driver:renew); Healthbars.lua's on Path R's: a unit without an entry
-- gets one from the runtime's ensure, read at once (Records.spawn with seed_now).
function Twin:resync()
	local d = self.d

	if d.marker.remove then
		d:renew()
		d.env.mod._custom_marker_units[d.unit] = true
		self.removed_frame = nil
		self.gone = false
	end

	if not self.Records.has(self.st, d.unit) then
		self.Records.spawn(self.st, d.unit, d.health_extension, d.features, true, d.breed)
	end
end

-- The number lists, num_next, and the texts of this frame.
function Twin:compare_numbers()
	local t = self.t_
	local d = self.d
	local e = self:entry()
	local where = string.format("frame %d (t = %.4f)", self.frame_count, d.t)
	local list = d.content.damage_numbers
	local counts = self.numbers

	if e then
		local node = e.num_head

		t.eq(e.n_num, #list, where .. ": numbers")

		for i = #list, 1, -1 do
			local dn = list[i]
			local at = where .. ": number " .. (#list - i + 1)

			t.ok(node, at .. " missing")
			t.eq(node.value, dn.value, at .. ": value")
			t.eq(node.time, dn.time, at .. ": time")
			t.eq(node.start_t, dn.start_time, at .. ": start time")
			t.eq(node.etime, dn.expand_time, at .. ": expand time")
			t.eq(node.expanding, dn.expand_duration ~= nil, at .. ": expanding")
			t.eq(node.shrink, dn.shrink_start_t or -1, at .. ": shrink start")
			t.eq(node.ws, dn.hit_weakspot == true, at .. ": weak spot")
			t.eq(node.crit, dn.was_critical == true, at .. ": critical")
			node = node.next
		end

		t.eq(node, false, where .. ": no further number")
		t.eq(e.num_next, d.content.add_on_next_number == true, where .. ": num_next")

		if e.ni > 0 then
			counts.numbered = counts.numbered + 1
		end
	elseif not d.marker.remove then
		-- A removed marker leaves the element after this update with what it held.
		t.eq(#list, 0, where .. ": the marker's numbers without an entry")
	end

	-- Every text drawn, in order: the marker's (its numbers, its DPS report, its label) against Path
	-- R's.
	local texts = d.texts
	local draws = self.stubs.draws
	local drawn = {}
	local numbers_drawn = 0

	for i = 1, #draws do
		if draws[i].kind == "text" then
			drawn[#drawn + 1] = draws[i]
		end
	end

	t.eq(#drawn, #texts, where .. ": texts")

	for i = 1, #texts do
		local hm, r = texts[i], drawn[i]
		local at = where .. ": text " .. i

		if r then
			t.eq(r.text, hm.text, at .. ": text")
			t.eq(r.font_size, hm.font_size, at .. ": font size")
			t.same(r.pos, { hm.x, hm.y, hm.z }, at .. ": position")
			t.same(r.color, hm.color, at .. ": colour")
		end

		if type(hm.text) == "number" then
			numbers_drawn = numbers_drawn + 1
			counts.drawn = counts.drawn + 1
			counts.crit = counts.crit + (hm.color[4] == 0 and hm.color[3] == 165 and 1 or 0)
			counts.weakspot = counts.weakspot + (hm.color[4] == 0 and hm.color[3] == 255 and 1 or 0)
			counts.shrinking = counts.shrinking + (hm.font_size < 17 and 1 or 0)
		elseif hm.text:find(" DPS$") then
			counts.dps = counts.dps + 1
		else
			counts.labels = counts.labels + 1
			counts.super_armour = counts.super_armour + (hm.text == "Carapace" and 1 or 0)
			counts.names = counts.names + (hm.text == "Scab Rager" and 1 or 0)
		end
	end

	if #list > 0 and numbers_drawn == 0 then
		if self.no_draw then
			counts.held = counts.held + 1
		elseif d.marker.draw then
			counts.advanced = counts.advanced + 1
		else
			counts.out_of_view = counts.out_of_view + 1
		end
	end
end

function Twin:run(seconds, dt)
	local stop = self.d.t + seconds

	while self.d.t < stop do
		self:frame(dt)
	end
end

function Twin:run_until(condition, max_seconds)
	local stop = self.d.t + max_seconds

	while not condition(self) do
		self.t_.ok(self.d.t < stop, "condition not reached in time")
		self:frame()
	end
end

-- Runs until the marker was removed, then one more frame: the record is gone too.
function Twin:run_to_removal(max_seconds)
	self:run_until(function(twin)
		return twin.removed_frame ~= nil
	end, max_seconds)

	local e = self:entry()

	self.t_.ok(e and e.remove, "the record is marked for removal in the marker's frame")
	self:frame_after_removal()
end

function Twin:frame_after_removal()
	local d = self.d
	local dt = self:next_dt()
	local t = d.t + dt

	d.t = t
	self.Records.update(self.st, dt, t)
	self.t_.eq(self:entry(), nil, "the record is released the frame after removal")
end

-- The main scripted fight. The marker's state decides when the hit during the fade-out comes.
local function main_fight(twin, shielded)
	local d = twin.d

	twin:run(0.3)
	twin:hit(450, { zone = "head" }) -- 30 %: the ghost trails over 0.06 s; a weak spot number
	twin:run(0.05)
	twin:ray(true)
	twin:run(0.25)
	twin:ray(false)
	twin:run(0.3)
	twin:heal(300) -- +20 %, animated, without a report
	twin:run(0.4)

	if shielded then
		twin:shield(40)
		twin:run(0.2)
		twin:shield(nil) -- an invalid read hides the shield line
		twin:run(0.1)
		twin:shield(40)
		twin:run(0.1)
	end

	-- A hit during the fade-out: the bar is back in full in that frame.
	twin:run_until(function()
		return d.content.fade_delay ~= nil
	end, 6)
	twin:run(0.15)
	twin.t_.ok(twin:entry().vis < 1, "fading")
	twin:hit(75)
	twin:frame()
	twin.t_.eq(twin:entry().vis, 1, "in full in the hit's frame")

	-- Window and fade run out, then the record waits a second and goes back to the candidates.
	twin:run_until(function()
		return d.content.visibility_delay == nil and d.content.fade_delay == nil
	end, 7)
	twin:run(1.3)
	twin.t_.eq(twin:entry().state, twin.Records.CAND, "a quiet record is a candidate again")
	twin.t_.eq(twin.promotions, 1)

	-- Back as a record: a small hit (no ghost animation), a big one, and a small one during the
	-- ghost's animation (the ghost keeps its old target and leaves a sliver). The second is critical,
	-- so the third starts a number of its own.
	twin:hit(120)
	twin:run(0.1)
	twin:hit(300, { crit = true })
	twin:run(0.02)
	twin:hit(30)
	twin:run(1)

	twin:kill()
	twin:run_to_removal(15)
end

-- The damage numbers and the info label are on in every case.
local function matrix_case(t, index, post_kill, show_dps, dps_duration, show_bar, show_healthbar, full_debug)
	local shielded = index % 2 == 1
	local twin = new_twin(t, {
		seed = 1000 + index,
		settings = {
			post_kill_display_duration = post_kill,
			show_dps = show_dps,
			dps_report_duration = dps_duration,
			show_bar = show_bar,
			show_damage_numbers = true,
			show_armour_type = true,
		},
		features = { show_healthbar = show_healthbar, show_dps = true, show_damage_numbers = true, show_info_label = true },
		full_debug = full_debug,
		shield = shielded and { 100, 100 } or nil,
	})

	main_fight(twin, shielded)
	t.eq(twin.promotions, 2, "promotions")

	return twin
end

local tests = {}

tests[#tests + 1] = { "records match the marker over the settings matrix", function(t)
	t.need_game_source()

	local index = 0
	local drawn = {}

	for _, post_kill in ipairs({ 0, 2 }) do
		for _, show_dps in ipairs({ true, false }) do
			for _, dps_duration in ipairs({ 0, 3 }) do
				for _, show_bar in ipairs({ true, false }) do
					for _, show_healthbar in ipairs({ true, false }) do
						for _, full_debug in ipairs({ false, true }) do
							index = index + 1

							local ok, twin = pcall(matrix_case, t, index, post_kill, show_dps, dps_duration, show_bar,
								show_healthbar, full_debug)

							if ok then
								for id, count in pairs(twin.drawn) do
									drawn[id] = (drawn[id] or 0) + count
								end

								for id, count in pairs(twin.numbers) do
									drawn["numbers_" .. id] = (drawn["numbers_" .. id] or 0) + count
								end
							else
								t.fail(string.format("post_kill %s, show_dps %s, dps %s, show_bar %s, show_healthbar %s, " ..
									"full_debug %s: %s", tostring(post_kill), tostring(show_dps), tostring(dps_duration),
									tostring(show_bar), tostring(show_healthbar), tostring(full_debug), tostring(twin)))
							end
						end
					end
				end
			end
		end
	end

	t.eq(index, 64)

	-- Every pass was drawn in some frames, and a post-kill hide kept a record visible without a bar.
	for _, id in ipairs({ "bar", "ghost_bar", "background", "shield_bar", "bar_end", "hidden_after_kill" }) do
		t.ok((drawn[id] or 0) > 0, id .. " was compared while drawn")
	end

	-- The numbers were compared drawn, as weak spot and critical ones too, and so were the DPS
	-- reports and the labels, a head's super armour among them.
	for _, id in ipairs({ "drawn", "crit", "weakspot", "shrinking", "dps", "labels", "super_armour" }) do
		t.ok((drawn["numbers_" .. id] or 0) > 0, "texts " .. id .. " were compared")
	end
end }

tests[#tests + 1] = { "an unset post-kill duration shows the dead bar for 1 s", function(t)
	local twin = new_twin(t, { seed = 7, settings = { show_bar = true, show_dps = false } })

	twin:run(0.2)
	twin:hit(300)
	twin:run(0.5)
	twin:kill()
	twin:frame()
	t.eq(twin:entry().pk_t, 1)
	twin:run_to_removal(3)
end }

tests[#tests + 1] = { "a post-kill time longer than the window keeps the window open as long", function(t)
	local twin = new_twin(t, {
		seed = 13,
		settings = { show_bar = true, show_dps = true, post_kill_display_duration = 8, dps_report_duration = 3 },
	})

	twin:run(0.2)
	twin:hit(300)
	twin:run(0.5)
	twin:kill()
	twin:frame()
	t.eq(twin:entry().window, 8)
	twin:run_to_removal(10)
end }

tests[#tests + 1] = { "a faded record killed with post-kill 0 and no DPS flashes for two frames", function(t)
	local twin = new_twin(t, {
		seed = 8,
		settings = { show_bar = true, show_dps = false, post_kill_display_duration = 0 },
	})
	local d = twin.d

	twin:run(0.2)
	twin:hit(300)
	twin:frame()
	twin:run_until(function()
		return d.content.visibility_delay == nil and d.content.fade_delay == nil
	end, 7)
	twin:run(0.3)
	t.eq(twin:entry().state, twin.Records.REC, "still a record within the hysteresis")
	twin.hm_visible_frames = 0
	twin:kill()
	twin:run_to_removal(1)
	t.eq(twin.hm_visible_frames, 2, "visible frames after the kill")
end }

tests[#tests + 1] = { "a candidate killed with nothing to show is released, where the marker flashes", function(t)
	local twin = new_twin(t, {
		seed = 9,
		settings = { show_bar = true, show_dps = false, post_kill_display_duration = 0 },
	})
	local d = twin.d

	-- A record that showed once, so the marker's line of sight is up, then a quiet candidate.
	twin:run(0.2)
	twin:hit(300)
	twin:frame()
	twin:run_until(function()
		return d.content.visibility_delay == nil and d.content.fade_delay == nil
	end, 7)
	twin:run(1.3)
	t.eq(twin:entry().state, twin.Records.CAND)

	-- The one-shot kill: the record side releases at once and shows nothing.
	twin.Records.on_unit_died(twin.st, d.unit, d.t)
	d:kill()

	local dt = twin:next_dt()

	twin.Records.update(twin.st, dt, d.t + dt)
	t.eq(twin:entry(), nil, "released at once")

	-- The marker shows the dead bar for its two frames.
	d:update(dt)
	t.ok(d.widget.alpha_multiplier > 0)
	d:update(twin:next_dt())
	t.ok(d.widget.alpha_multiplier > 0 and d.marker.remove == true)
end }

tests[#tests + 1] = { "a candidate killed with only a DPS report to show is kept for it, as the marker keeps it", function(t)
	local twin = new_twin(t, {
		seed = 15,
		settings = { show_bar = true, show_dps = true, dps_report_duration = 3, post_kill_display_duration = 0 },
		features = { show_healthbar = true, show_dps = true },
	})
	local d = twin.d

	twin:run(0.2)
	twin:hit(300)
	twin:frame()
	twin:run_until(function()
		return d.content.visibility_delay == nil and d.content.fade_delay == nil
	end, 7)
	twin:run(1.3)
	t.eq(twin:entry().state, twin.Records.CAND)

	-- The one-shot kill: the record side promotes it for its report (death_draws), hides its bar at
	-- once (post-kill 0) and draws the report for 3 s, frame by frame as the marker.
	twin:kill()
	twin:frame()
	t.eq(twin:entry().state, twin.Records.REC, "kept for the report")
	t.eq(twin:entry().pk_visible, false)
	twin:run_to_removal(5)
	t.eq(twin.promotions, 2)
	t.ok(twin.numbers.dps > 3 * 30, "the report was compared in " .. twin.numbers.dps .. " frames")
end }

tests[#tests + 1] = { "a record's first life: a small hit during the ghost's animation, a heal, a kill", function(t)
	local twin = new_twin(t, { seed = 11, settings = { show_bar = true, show_dps = true } })

	twin:run(0.3)
	twin:hit(450)
	twin:run(0.03)
	twin:hit(40) -- during the ghost's animation: the ghost keeps its old target
	twin:run(0.5)
	twin:heal(400)
	twin:run(0.6)
	twin:hit(600)
	twin:run(0.4)
	twin:kill()
	twin:run_to_removal(5)
	t.eq(twin.promotions, 1)
end }

tests[#tests + 1] = { "a ghost stuck above the health stays when the record comes back", function(t)
	local twin = new_twin(t, { seed = 14, settings = { show_bar = true, show_dps = true }, shield = { 100, 100 } })
	local d = twin.d

	twin:run(0.2)
	twin:hit(450) -- 30 %: the ghost trails over 0.06 s
	twin:frame()
	twin:hit(30) -- 2 % during the ghost's animation: the ghost stops at 70 %, above the health
	twin:frame()
	twin:run_until(function()
		return d.content.visibility_delay == nil and d.content.fade_delay == nil
	end, 7)
	twin:run(1.3)
	t.eq(twin:entry().state, twin.Records.CAND)

	-- A shield block brings it back without a health change: the stuck ghost shows again.
	twin:shield(60)
	twin:report()
	twin:run(0.5)
	t.eq(twin.promotions, 2)
	t.ok(twin:entry().w_g > 0, "the ghost sliver is drawn")
end }

-- Random hits, heals and shield changes (with a report, as a shield block has one; heals get one
-- here so the sweep's delay stays out of the comparison) and quiet gaps that send the record back
-- to the candidates. A record that comes back keeps its bar logic, so a ghost that stuck above the
-- health stays as on the marker.
tests[#tests + 1] = { "random fights with records coming back match the marker", function(t)
	t.need_game_source()

	local rng = 4242

	local function random(n)
		rng = rng * 16807 % 2147483647

		return rng % n + 1
	end

	local promotions = 0

	for seed = 1, 150 do
		local twin = new_twin(t, { seed = 500 + seed, settings = { show_bar = true, show_dps = true },
			shield = { 100, 100 } })

		twin:run(0.2)

		for _ = 1, 8 do
			local op = random(4)

			if op == 1 then
				twin:hit(random(400))
			elseif op == 2 then
				twin:heal(random(400))
				twin:report()
			elseif op == 3 then
				twin:shield(random(100))
				twin:report()
			else
				twin:run(random(8))
			end

			twin:run(random(10) * 0.05)

			if twin.d.health.damage >= 1500 then
				break
			end
		end

		twin:run(1)
		promotions = promotions + twin.promotions
	end

	t.ok(promotions > 200, "records came back: " .. promotions)
end }

tests[#tests + 1] = { "spawn damage before the first frame is taken over, not shown", function(t)
	local twin = new_twin(t, { seed = 12, settings = { show_bar = true } })

	twin.d:damage(500)
	twin:run(0.5)
	t.eq(twin:entry().state, twin.Records.CAND)
	t.eq(twin:entry().damage, 500)
	t.eq(twin.d.content.damage_taken, 500)
	twin:hit(100)
	twin:run(0.5)
	t.eq(twin:entry().state, twin.Records.REC)
end }

-- ---------------------------------------------------------------------------
-- Damage numbers and numbered candidates
-- ---------------------------------------------------------------------------

-- A twin with the damage numbers and the info label (armour type) on (the settings and the breed's
-- switches). options as new_twin's; settings and features are added to.
local function numbers_twin(t, options)
	options = options or {}

	local settings = { show_bar = true, show_damage_numbers = true, show_dps = false, post_kill_display_duration = 2,
		show_armour_type = true }
	local features = { show_healthbar = true, show_damage_numbers = true, show_dps = true, show_info_label = true }

	for k, v in pairs(options.settings or {}) do
		settings[k] = v
	end

	for k, v in pairs(options.features or {}) do
		features[k] = v
	end

	options.settings = settings
	options.features = features
	options.seed = options.seed or 77

	return new_twin(t, options)
end

-- Draws nothing until the record is a numbered candidate (its window, fade and quiet second are over), and for `extra`
-- seconds more. Its numbers are as old as before.
local function demote_without_draw(twin, extra)
	local t = twin.t_

	twin:set_no_draw(true)
	twin:run_until(function()
		local e = twin:entry()

		return e and e.state == twin.Records.CAND
	end, 9)
	twin:run(extra or 0)
	twin:set_no_draw(false)
	t.ok(twin:entry().ni > 0, "a numbered candidate")
end

-- Runs until condition() holds, 9 s at most, and checks that the entry's newest number, which nothing merges into and
-- which does not run out meanwhile, grows older by the frame's time in each frame.
local function count_down(twin, condition, what)
	local t = twin.t_
	local number = twin:entry().num_head
	local stop = twin.d.t + 9

	repeat
		local time, now = number.time, twin.d.t

		twin:frame()
		t.near(number.time, time + (twin.d.t - now), 1e-9, what .. ": once a frame")
		t.ok(twin.d.t < stop, what .. ": not reached in time")
	until condition(number)
end

-- The scripted cases, each run on the host and a client; a planted defect runs some of them again.
local CASES = {}

CASES.merges = function(t, client)
	local twin = numbers_twin(t, { client = client, seed = 31 })

	twin:run(0.2)
	-- A burst within the merge window, a head hit, a critical hit and the hit after it, a value of
	-- 100 and more, a 0-damage report, a heal with its report.
	twin:hit(40)
	twin:frame()
	twin:hit(35)
	twin:frame()
	twin:hit(20, { zone = "head" })
	twin:run(0.3)
	twin:hit(150, { crit = true })
	twin:frame()
	twin:hit(25)
	twin:run(0.5)
	twin:report(0)
	twin:run(0.2)
	twin:heal(100)
	twin:report(0)
	twin:run(3.5)
	t.ok(twin.numbers.merged >= 0 and twin.st.num_pool.n_merged > 0, "numbers merged")
	t.ok(twin.numbers.crit > 0 and twin.numbers.weakspot > 0, "critical and weak spot numbers drawn")
	t.eq(twin:entry().n_num, 0, "all ran out")

	return twin
end

-- The newest number's value is capped at the max health: 1399.5 makes 1400, the kill 101.
CASES.clamp = function(t, client)
	local twin = numbers_twin(t, { client = client, seed = 32 })

	twin:run(0.2)
	twin:hit(1399.5)
	twin:frame(1 / 60)
	twin:kill()
	twin:frame(1 / 60)
	t.eq(twin:entry().num_head.value, 1500, "capped")
	twin:run_to_removal(3)

	return twin
end

-- The merge window's edges, with frame times the twin sets: a hit 0.1999 s after the newest's start
-- merges, one 0.2 s after starts a new number (the same comparison on both sides).
CASES.edges = function(t, client)
	local twin = numbers_twin(t, { client = client, seed = 33 })

	twin:run(0.2)
	twin:hit(10)
	twin:frame(0.1)
	twin:frame(0.0999)
	twin:hit(10)
	twin:frame(0.0001)
	t.eq(twin:entry().n_num, 1, "0.1999 s: merged")
	twin:frame(0.1)
	twin:frame(0.1)
	twin:hit(10)
	twin:frame(1 / 60)
	t.eq(twin:entry().n_num, 2, "0.2 s: a new number")
	twin:run(1)

	return twin
end

-- The kill number at post-kill 0 and 2, DPS on and off.
CASES.kills = function(t, client)
	for _, post_kill in ipairs({ 0, 2 }) do
		for _, show_dps in ipairs({ false, true }) do
			local twin = numbers_twin(t, {
				client = client,
				seed = 34,
				settings = { post_kill_display_duration = post_kill, show_dps = show_dps, dps_report_duration = 3 },
			})

			twin:run(0.2)
			twin:hit(300)
			twin:run(0.5)
			twin:kill()
			twin:run_to_removal(6)
		end
	end
end

-- Numbers off in the middle of a number, on again, and the switches of the matrix below.
CASES.switches = function(t, client)
	local twin = numbers_twin(t, { client = client, seed = 35 })

	twin:run(0.2)
	twin:hit(100)
	twin:run(0.5)
	twin:set("show_damage_numbers", false)
	twin:run(0.3)
	t.eq(twin:entry().n_num, 0, "cleared at the next update")
	twin:set("show_damage_numbers", true)
	twin:run(0.3)
	twin:hit(50)
	twin:run(0.3)
	twin:set_feature("show_damage_numbers", false)
	twin:frame()
	twin:set_feature("show_damage_numbers", true)
	twin:run(0.2)
	twin:hit(50)
	twin:run(0.2)
	twin:set_full_debug(true)
	twin:hit(60)
	twin:run(0.5)
	twin:set_full_debug(false)
	twin:run(3)

	return twin
end

-- Numbers count down off the screen and behind the camera as in view, and stand still only while the HUD is hidden. Back
-- in view within its 3 s a number is drawn for the rest of them; back later nothing is left.
CASES.out_of_view = function(t, client)
	local twin = numbers_twin(t, { client = client, seed = 36 })
	local counts = twin.numbers

	twin:run(0.2)

	local start = twin.d.t

	twin:hit(100)
	twin:run(0.5)

	local drawn = counts.drawn
	local number = twin:entry().num_head

	twin:offscreen(0.7)
	twin:offscreen(0.7, true)
	t.eq(counts.drawn, drawn, "not drawn out of view")
	t.ok(counts.out_of_view > 0, "frames out of view")
	t.eq(twin:entry().num_head, number)
	t.near(number.time, twin.d.t - start, 1e-9, "as old as the time since its hit")
	t.eq(number.expanding, false, "it popped in long ago")
	twin:frame()
	t.eq(counts.drawn, drawn + 1, "drawn again")

	local time = number.time

	twin:hidden(2)
	t.eq(number.time, time, "a hidden HUD's numbers stand still")
	twin:run_until(function()
		return twin:entry().n_num == 0
	end, 2)
	t.ok(twin.d.t - start - 2 >= 3 and twin.d.t - start - 2 < 3.1, "gone 3 s of shown HUD after the hit")

	-- A critical number and one after it, both gone when the enemy comes back.
	twin:hit(40, { crit = true })
	twin:frame()
	twin:hit(30)
	twin:run(0.2)
	drawn = counts.drawn
	twin:offscreen(3.1)
	t.eq(twin:entry().n_num, 0, "run out off the screen")
	twin:run(0.5)
	t.eq(counts.drawn, drawn, "no old number")
	twin:hit(40)
	twin:run(3.2)
	t.eq(twin:entry().n_num, 0)

	return twin
end

-- Hits that land out of view, one of them critical: each number's expand is over when the enemy comes back, so it is
-- drawn at its plain size and doesn't pop in then.
CASES.pop_in = function(t, client)
	local twin = numbers_twin(t, { client = client, seed = 51 })

	twin:run(0.2)

	for _, crit in ipairs({ false, true }) do
		twin:go_off_screen()
		twin:hit(50, { crit = crit })
		twin:run(0.5)
		twin:come_back()
		t.eq(twin.numbers.drawn, 0, "not drawn yet")
		twin:frame()

		local texts = twin.stubs.draws

		t.eq(texts[1].kind, "text")
		t.near(texts[1].font_size, 17 * (crit and 1.5 or 1.2), 1e-9, "its plain size")
		twin:run(3)
		t.eq(twin:entry().n_num, 0)
		twin.numbers.drawn = 0
	end

	return twin
end

-- A hit off the screen during the fade-out: back in view after a second the healthbar is in full, and the hit's number is
-- drawn for the rest of its 3 s. Then number and window run out off the screen, and a hit after the fade shows both again.
CASES.hit_in_fade_out_of_view = function(t, client)
	local twin = numbers_twin(t, { client = client, seed = 52 })

	twin:run(0.2)
	twin:hit(100)
	twin:frame()

	local e = twin:entry()

	twin:run_until(function()
		return e.vis < 0.5
	end, 6)
	t.ok(e.vis > 0 and e.n_num == 0, "halfway through the fade, the first number gone")
	twin:go_off_screen()

	local start, drawn = twin.d.t, twin.numbers.drawn

	twin:hit(60)
	twin:frame()
	t.eq(e.vis, 1, "in full in the hit's frame, out of view too")
	twin:run(1)
	twin:come_back()
	twin:frame()
	t.eq(e.vis, 1)
	t.eq(twin.numbers.drawn, drawn + 1, "its number is drawn")
	t.near(e.num_head.time, twin.d.t - start, 1e-9, "as old as the time since the hit")
	twin:run(1)
	twin:offscreen(3.1)
	t.ok(e.n_num == 0 and e.vis < 1, "its number and its window ran out off the screen")
	twin:run_until(function()
		return e.vis == 0
	end, 0.4)
	twin:hit(30)
	twin:frame()
	t.ok(e.vis == 1 and e.n_num == 1, "in full again with a new number")
	twin:run(3.2)
	t.eq(e.n_num, 0)

	return twin
end

-- A dead enemy's numbers count down out of view and behind a wall as well, for its post-kill time.
CASES.corpse_out_of_view = function(t, client)
	local twin = numbers_twin(t, { client = client, seed = 53, settings = { post_kill_display_duration = 8, show_dps = false } })

	twin:run(0.2)
	twin:hit(100)
	twin:run(0.3)
	twin:kill()
	twin:frame()

	local number = twin:entry().num_head
	local time, now = number.time, twin.d.t

	twin:offscreen(0.6)
	twin:offscreen(0.6, true)
	twin:ray(true)
	twin:run(0.6)
	t.ok(twin:entry().dying and twin.d.widget.alpha_multiplier == 0, "a corpse behind a wall")
	t.near(number.time, time + (twin.d.t - now), 1e-9, "as old as in view")
	twin:ray(false)
	twin:run_to_removal(10)

	return twin
end

-- A number that is still there when its record becomes a candidate, which takes some seconds without a draw. The last
-- frames before the demotion are drawn again: its number counts down once a frame as the record's, in the frame of the
-- demotion and as the candidate's (the marker does it in its update, Path R from the draw's list), in view, off the
-- screen and in the frames in which a hit brings the record back.
CASES.demotion = function(t, client)
	local twin = numbers_twin(t, { client = client, seed = 37 })
	local Records = twin.Records

	twin:run(0.2)
	twin:hit(100)
	twin:run(0.3)
	twin:set_no_draw(true)
	twin:run_until(function()
		return twin:entry().quiet_t > 0.9
	end, 9)
	twin:set_no_draw(false)
	t.ok(twin.numbers.held > 0, "stood still without a draw")
	count_down(twin, function()
		return twin:entry().state == Records.CAND
	end, "to the demotion")
	t.ok(twin:entry().ni > 0, "a numbered candidate")
	count_down(twin, function(number)
		return number.time > 1
	end, "a candidate in view")
	twin:go_off_screen()
	count_down(twin, function(number)
		return number.time > 1.5
	end, "a candidate off the screen")
	twin:come_back()
	t.ok(twin.numbers.advanced > 0 and twin.numbers.out_of_view > 0, "in view, not drawn, and out of view")

	local number = twin:entry().num_head
	local time, now = number.time, twin.d.t

	twin:hit(60)
	twin:run(0.2)
	t.eq(twin:entry().state, Records.REC)
	t.eq(twin:entry().n_num, 2, "the old number and the new one")
	t.near(number.time, time + (twin.d.t - now), 1e-9, "once a frame over the promotion too")
	twin:run(3)

	return twin
end

-- A critical number kept through a demotion: num_next stays as add_on_next_number does, while a
-- candidate; the hit then starts a number of its own (the newest's hit was over 6 s ago).
CASES.crit_through_demotion = function(t, client)
	local twin = numbers_twin(t, { client = client, seed = 38 })

	twin:run(0.2)
	twin:hit(100, { crit = true })
	twin:run(0.2)
	demote_without_draw(twin, 1)
	t.eq(twin:entry().num_next, true)
	twin:hit(30)
	twin:run(0.5)
	twin:hit(30)
	twin:run(3.5)

	return twin
end

-- A numbered candidate whose numbers run out, off the screen and in view, then a hit.
CASES.expiry = function(t, client)
	local twin = numbers_twin(t, { client = client, seed = 39 })

	twin:run(0.2)
	twin:hit(100)
	twin:run(0.3)
	demote_without_draw(twin)
	twin:offscreen(1)
	twin:run_until(function()
		return twin:entry().n_num == 0
	end, 1.8)
	twin:frame()
	t.eq(twin:entry().ni, 0, "off the list at the next update")
	twin:hit(50)
	twin:run(3.5)

	return twin
end

-- Numbers off and on while a numbered candidate whose newest number is critical: the clear keeps
-- num_next, as the marker's keeps add_on_next_number.
CASES.off_on_member = function(t, client)
	local twin = numbers_twin(t, { client = client, seed = 40 })

	twin:run(0.2)
	twin:hit(40)
	twin:run(0.3)
	twin:hit(80, { crit = true })
	twin:run(0.2)
	demote_without_draw(twin)
	twin:set("show_damage_numbers", false)
	twin:run(0.2)
	t.eq(twin:entry() and twin:entry().n_num or 0, 0)
	twin:set("show_damage_numbers", true)
	twin:run(0.5)
	twin:hit(30)
	twin:run(0.1)
	twin:hit(30)
	twin:run(3.5)

	return twin
end

-- An older number runs out in view while the newest, a critical one, is under 0.2 s old; a hit within
-- 0.2 s of the critical one then starts a new number (add_on_next_number), which a drop that reset
-- num_next would merge.
CASES.expiry_under_crit = function(t, client)
	local twin = numbers_twin(t, { client = client, seed = 41 })
	local dt = 1 / 60

	twin:run(0.2, dt)
	twin:hit(40)
	twin:run(2.9, dt)
	twin:hit(80, { crit = true })
	twin:frame(dt)
	t.eq(twin:entry().n_num, 2)
	twin:run(0.12, dt)
	t.eq(twin:entry().n_num, 1, "the older one ran out between the two hits")
	twin:hit(30)
	twin:frame(dt)
	t.eq(twin:entry().n_num, 2, "a new number after the critical one")
	twin:run(3.5)

	return twin
end

-- A numbered candidate dies at post-kill 2 with DPS off: read at once, the kill number beside the
-- old one.
CASES.member_death = function(t, client)
	local twin = numbers_twin(t, { client = client, seed = 42, settings = { post_kill_display_duration = 2 } })

	twin:run(0.2)
	twin:hit(100)
	twin:run(0.3)
	demote_without_draw(twin)
	twin:run(0.3)
	twin:kill()
	twin:frame()
	t.eq(twin:entry().state, twin.Records.REC)
	t.eq(twin:entry().dying, true)
	t.eq(twin:entry().n_num, 2)
	twin:run_to_removal(4)

	return twin
end

-- The HUD hidden while a numbered candidate, a heal and a shield change on it, each with a report.
CASES.member_events = function(t, client)
	local twin = numbers_twin(t, { client = client, seed = 43, shield = { 100, 100 } })

	twin:run(0.2)
	twin:hit(100)
	twin:run(0.3)
	demote_without_draw(twin)
	twin:hidden(1.5)
	twin:run(0.3)
	twin:heal(50)
	twin:report(0)
	twin:run(0.2)
	t.eq(twin:entry().state, twin.Records.REC, "the heal brings it back")
	twin:run(0.3)
	demote_without_draw(twin)
	twin:shield(60)
	twin:report(0)
	twin:run(0.2)
	t.eq(twin:entry().state, twin.Records.REC, "the shield change brings it back")
	twin:run(3)

	return twin
end

-- The DPS report: damage before the first frame left out of it, the total for a kill within 1 s of
-- the first damage, per second after, the report's last frame, and the report turned off while it
-- shows.
CASES.dps = function(t, client)
	for _, seconds in ipairs({ 0.6, 2.4 }) do
		local twin = numbers_twin(t, {
			client = client,
			seed = 46,
			settings = { show_dps = true, dps_report_duration = 2, post_kill_display_duration = 1 },
		})

		twin.d:damage(200)
		twin:run(0.2)
		twin:hit(150)
		twin:run(seconds)
		twin:hit(70, { zone = "head" })
		twin:frame()
		twin:kill()
		twin:run_to_removal(5)
		t.ok(twin.numbers.dps > 60, "the report compared: " .. twin.numbers.dps)
	end

	local twin = numbers_twin(t, {
		client = client,
		seed = 47,
		settings = { show_dps = true, dps_report_duration = 3, post_kill_display_duration = 0 },
	})

	twin:run(0.2)
	twin:hit(450)
	twin:run(1.7)
	twin:kill()
	twin:run(0.5)
	twin:set("show_dps", false)
	twin:frame()
	t.eq(twin:entry().dps_text, false, "gone at the next update")
	twin:run_to_removal(5)

	return twin
end

-- A numbered candidate killed at post-kill 0 with the DPS report on: kept for the report, its kill
-- number made and cleared by the post-kill hide in the same update, the report drawn.
CASES.member_dps_kill = function(t, client)
	local twin = numbers_twin(t, {
		client = client,
		seed = 48,
		settings = { show_dps = true, dps_report_duration = 3, post_kill_display_duration = 0 },
	})

	twin:run(0.2)
	twin:hit(100)
	twin:run(0.3)
	demote_without_draw(twin)
	twin:run(0.3)
	twin:kill()
	twin:frame()

	local e = twin:entry()

	t.eq(e.state, twin.Records.REC, "kept for the report")
	t.eq(e.n_num, 0, "the kill number cleared by the hide")
	t.ok(e.dps_text, "the report")
	twin:run_to_removal(5)
	t.ok(twin.numbers.dps > 0)

	return twin
end

-- The breed turned off for an update and on again: the marker goes in that update and the resync
-- gives the unit a new one, whose DPS report counts from its own baseline and first damage; Path R
-- lets the candidate go in that update and the resync's ensure gives it a new entry.
CASES.breed_toggle = function(t, client)
	local twin = numbers_twin(t, {
		client = client,
		seed = 49,
		settings = { show_dps = true, dps_report_duration = 3, post_kill_display_duration = 2 },
	})

	twin:run(0.2)
	twin:hit(100)
	twin:run(0.3)
	demote_without_draw(twin)
	twin:run(0.1)
	twin:set_feature("enabled", false)
	twin:frame()
	t.eq(twin:entry(), nil, "let go in the update")
	t.eq(twin.d.marker.remove, true, "the marker removed in the same update")
	twin:set_feature("enabled", true)
	twin:resync()
	twin:run(0.3)
	twin:hit(200)
	twin:run(1.5)
	twin:kill()
	twin:run_to_removal(6)
	t.ok(twin.numbers.dps > 0)

	return twin
end

-- The info label: the armour type by the zone of the last hit on the host (a client's is never
-- named), one without a health change, the enemy's name, full debug, off and on, through a
-- demotion and a promotion, and its post-kill hide.
CASES.labels = function(t, client)
	local twin = numbers_twin(t, {
		client = client,
		seed = 50,
		settings = { show_damage_numbers = false, show_dps = true, dps_report_duration = 2, post_kill_display_duration = 0 },
	})
	local d = twin.d

	twin:run(0.2)
	twin:hit(100)
	twin:run(0.2)
	twin:hit(50, { zone = "head" })
	twin:run(0.2)
	twin:hit(50, { zone = "torso" })
	twin:run(0.2)

	-- On the host, damage with no report names a zone too (Damage.deal_damage outside an attack, as
	-- grudge_marks_utils.lua:547 deals it); the host reads its records every frame. A client sees
	-- every health change with its report here.
	if not client then
		twin:hit(25, { zone = "head", no_report = true })
		twin:run(0.2)
		twin:hit(25, { zone = "torso", no_report = true })
		twin:run(0.2)
	end

	-- A hit on the head with no health change, and its report.
	if not client then
		d:set_last_hit("teammate", "head", false)
	end

	twin:report(0, true)
	twin:run(0.2)
	twin:set_feature("info_label_content", "enemy_name")
	twin:run(0.2)
	twin:set_full_debug(true)
	twin:run(0.2)
	twin:set_full_debug(false)
	twin:set_feature("info_label_content", "armour_type")
	twin:set("show_armour_type", false)
	twin:run(0.2)
	twin:set("show_armour_type", true)
	twin:run(0.2)
	-- Through a demotion, with the zone moved and the mode changed while a candidate.
	twin:set("show_damage_numbers", true)
	twin:hit(40, { zone = "head" })
	twin:run(0.3)
	demote_without_draw(twin)
	twin:set_feature("info_label_content", "enemy_name")
	twin:run(0.2)
	twin:hit(30)
	twin:run(0.5)
	twin:set_feature("info_label_content", "armour_type")
	twin:hit(30, { zone = "head" })
	twin:run(0.5)
	-- The breed's bar off: the label shows without it, alone once the numbers ran out.
	twin:set_feature("show_healthbar", false)
	twin:hit(20)
	twin:run(3.5)
	twin:set_feature("show_healthbar", true)
	-- The kill at post-kill 0 with the DPS report: the label goes with the post-kill hide.
	twin:kill()
	twin:run_to_removal(4)
	t.ok(twin.numbers.labels > 30, "labels compared: " .. twin.numbers.labels)
	t.ok(twin.numbers.names > 0, "the enemy's name compared")
	t.ok((twin.numbers.super_armour > 0) == not client, "super armour on the host only: " .. twin.numbers.super_armour)

	return twin
end

-- A zone named by a report without a health change while a candidate, then a shield change brings
-- it back without reading the zone: the host's reports keep a candidate's zone.
CASES.zone_shield = function(t, client)
	local twin = numbers_twin(t, { client = client, seed = 61, shield = { 100, 100 } })

	twin:run(0.2)
	twin:hit(100)
	twin:run(0.3)
	demote_without_draw(twin)

	if not client then
		twin.d:set_last_hit("teammate", "head", false)
	end

	twin:report(0, true)
	twin:run(0.2)
	twin:shield(60)
	twin:report(0)
	twin:run(0.5)
	t.eq(twin:entry().state, twin.Records.REC, "the shield change brings it back")

	return twin
end

-- The zone named while the label follows none (the enemy-name mode, the numbers off), then the
-- armour type mode: the marker reads the zone in every update, Path R at the refresh.
CASES.zone_untracked = function(t, client)
	local twin = numbers_twin(t, { client = client, seed = 62,
		settings = { show_damage_numbers = false }, features = { info_label_content = "enemy_name" } })

	twin:run(0.2)
	twin:hit(100)
	twin:run(0.3)
	twin:hit(50, { zone = "head" })
	twin:run(0.3)
	twin:set_feature("info_label_content", "armour_type")
	twin:run(0.5)

	return twin
end

-- Settings changed during the post-kill time: the numbers off, the label's mode, the label off.
CASES.post_kill_settings = function(t, client)
	local twin = numbers_twin(t, { client = client, seed = 63,
		settings = { post_kill_display_duration = 2, show_dps = true, dps_report_duration = 3 } })

	twin:run(0.2)
	twin:hit(100, { zone = "head" })
	twin:run(0.3)
	twin:kill()
	twin:run(0.3)
	twin:set("show_damage_numbers", false)
	twin:run(0.3)
	twin:set_feature("info_label_content", "enemy_name")
	twin:run(0.3)
	twin:set("show_armour_type", false)
	twin:run_to_removal(5)

	return twin
end

for _, client in ipairs({ false, true }) do
	local where = client and "client" or "host"

	tests[#tests + 1] = { "damage numbers match the marker, bit for bit, in scripted cases (" .. where .. ")", function(t)
		t.need_game_source()

		local names, failures = {}, {}

		for name in pairs(CASES) do
			names[#names + 1] = name
		end

		table.sort(names)

		for i = 1, #names do
			local ok, err = pcall(CASES[names[i]], t, client)

			if not ok then
				failures[#failures + 1] = names[i] .. ": " .. tostring(err)
			end
		end

		if #failures > 0 then
			t.fail(table.concat(failures, "\n"))
		end
	end }
end

-- The texts' settings of increment 18b: saved at the options page's defaults, or with values that are no size, colour,
-- animation or limit, every text is still the marker's.
tests[#tests + 1] = { "damage numbers match the marker with the texts' settings saved at their defaults, and with broken ones", function(t)
	t.need_game_source()

	local SAVED = {
		defaults = { damage_number_animation = "full", damage_number_limit = "all", size = 100, colors = {
			damage_number_normal = { 255, 255, 255, 255 }, damage_number_weakspot = { 255, 255, 255, 0 },
			damage_number_critical = { 255, 255, 165, 0 }, dps_report = { 255, 255, 255, 255 }, info_label = { 255, 255, 255, 255 } } },
		broken = { damage_number_animation = 3, damage_number_limit = "5", size = "50", colors = {
			damage_number_normal = { 0, 0, 0 }, damage_number_weakspot = "yellow", damage_number_critical = { 1, "2", 3, 4 },
			dps_report = {}, info_label = 7 } },
	}
	local original = numbers_twin
	local failures, ran = {}, 0

	for saved, values in pairs(SAVED) do
		numbers_twin = function(t_, options)
			options = options or {}

			local settings = { damage_number_animation = values.damage_number_animation,
				damage_number_limit = values.damage_number_limit }

			for kind, color in pairs(values.colors) do
				settings[kind .. "_size"], settings[kind .. "_color"] = values.size, color
			end

			for k, v in pairs(options.settings or {}) do
				settings[k] = v
			end

			options.settings = settings
			ran = ran + 1

			return original(t_, options)
		end

		for name, case in pairs(CASES) do
			local ok, err = pcall(case, t, saved == "broken")

			if not ok then
				failures[#failures + 1] = saved .. ", " .. name .. ": " .. tostring(err)
			end
		end
	end

	numbers_twin = original
	t.ok(ran >= 30, ran .. " fights")
	t.eq(table.concat(failures, "\n"), "")
end }

tests[#tests + 1] = { "texts over the switches: numbers and label, global and per enemy, label mode, full debug, post-kill (128 cases)", function(t)
	t.need_game_source()

	local index = 0
	local labels, names = 0, 0

	for _, numbers in ipairs({ true, false }) do
		for _, numbers_enemy in ipairs({ true, false }) do
			for _, label in ipairs({ true, false }) do
				for _, label_enemy in ipairs({ true, false }) do
					for _, mode in ipairs({ "armour_type", "enemy_name" }) do
						for _, full_debug in ipairs({ false, true }) do
							for _, post_kill in ipairs({ 0, 2 }) do
								index = index + 1

								local ok, err = pcall(function()
									local twin = numbers_twin(t, {
										seed = 2000 + index,
										settings = { show_damage_numbers = numbers, show_armour_type = label,
											post_kill_display_duration = post_kill, show_dps = true, dps_report_duration = 3 },
										features = { show_damage_numbers = numbers_enemy, show_info_label = label_enemy,
											info_label_content = mode },
										full_debug = full_debug,
									})

									twin:run(0.2)
									twin:hit(200, { zone = "head" })
									twin:frame()
									twin:hit(50)
									twin:run(0.4)
									twin:hit(120, { crit = true })
									twin:run(1)
									twin:kill()
									twin:run_to_removal(6)
									labels = labels + twin.numbers.labels
									names = names + twin.numbers.names
								end)

								if not ok then
									t.fail(string.format("numbers %s/%s, label %s/%s, %s, full debug %s, post-kill %s: %s",
										tostring(numbers), tostring(numbers_enemy), tostring(label), tostring(label_enemy), mode,
										tostring(full_debug), tostring(post_kill), tostring(err)))
								end
							end
						end
					end
				end
			end
		end
	end

	t.eq(index, 128)
	t.ok(labels > 0 and names > 0, "labels compared: " .. labels .. ", names " .. names)
end }

-- I2 for a numbered candidate: killed with nothing to draw (post-kill 0, DPS off), it is released;
-- the marker flashes its old numbers and the kill number for two frames.
tests[#tests + 1] = { "a numbered candidate killed with nothing to draw is released with its numbers", function(t)
	local twin = numbers_twin(t, { seed = 44, settings = { post_kill_display_duration = 0, show_dps = false } })
	local d = twin.d

	twin:run(0.2)
	twin:hit(100)
	twin:run(0.3)
	demote_without_draw(twin)

	local pool = twin.st.num_pool

	-- Compared up to here; the kill is the difference by design.
	twin.Records.on_unit_died(twin.st, d.unit, d.t)
	d:kill()

	local dt = twin:next_dt()

	twin.Records.update(twin.st, dt, d.t + dt)
	t.eq(twin:entry(), nil, "released at once")
	t.eq(twin.st.n_numc, 0)
	t.eq(pool.n_live, 0)
	t.eq(pool.n_free + pool.n_live, pool.n_created)
	d:update(dt)
	t.ok(#d.content.damage_numbers == 2 and d.widget.alpha_multiplier > 0, "the marker's flash")
end }

-- Random fights: hits (some critical or on the head), heals and shield changes with reports, quiet gaps, stretches of 0
-- to 3 s off the screen or behind the camera, and of 0 to 10 s without a draw, so records go back
-- to the candidates with their numbers. 100 on the host, 100 on a client.
tests[#tests + 1] = { "random fights with numbers out of view, numbered candidates and records coming back match the marker", function(t)
	t.need_game_source()

	local rng = 777

	local function random(n)
		rng = rng * 16807 % 2147483647

		return rng % n + 1
	end

	local numbered, merged, drawn, out_of_view, held, back = 0, 0, 0, 0, 0, 0

	for seed = 1, 200 do
		local client = seed > 100
		local ok, err = pcall(function()
			local twin = numbers_twin(t, { seed = 900 + seed, client = client, shield = { 100, 100 } })

			twin:run(0.2)

			for _ = 1, 10 do
				local op = random(7)

				if op == 1 or op == 2 then
					local roll = random(6)

					twin:hit(random(300), { zone = roll == 1 and "head" or nil, crit = roll == 2 })
				elseif op == 3 then
					twin:heal(random(300))
					twin:report(0)
				elseif op == 4 then
					twin:shield(random(100))
					twin:report(0)
				elseif op == 5 then
					twin:offscreen((random(7) - 1) * 0.5, random(2) == 1)
					back = back + (twin:entry().n_num > 0 and 1 or 0)
				elseif op == 6 then
					twin:without_draw(random(11) - 1)
				else
					twin:run(random(8))
				end

				twin:run(random(6) * 0.05)

				if twin.d.health.damage >= 1500 then
					break
				end
			end

			twin:run(1)
			numbered = numbered + twin.st.n_numbered
			merged = merged + twin.st.num_pool.n_merged
			drawn = drawn + twin.numbers.drawn
			out_of_view = out_of_view + twin.numbers.out_of_view
			held = held + twin.numbers.held
		end)

		if not ok then
			t.fail("seed " .. seed .. (client and " (client)" or " (host)") .. ": " .. tostring(err))
		end
	end

	t.ok(numbered > 0, "demotions that kept numbers: " .. numbered)
	t.ok(merged > 0, "merged numbers: " .. merged)
	t.ok(drawn > 1000, "numbers drawn: " .. drawn)
	t.ok(out_of_view > 1000 and held > 1000, "frames out of view: " .. out_of_view .. ", without a draw: " .. held)
	t.ok(back > 10, "back in view with numbers left: " .. back)
end }

-- ---------------------------------------------------------------------------
-- R3: the DoT and debuff indicators' states and slots, and the visibility they give
-- ---------------------------------------------------------------------------

local Fake, Fixture, Parity, Scenarios

local function status_support(t)
	Fake = Fake or dofile(t.root .. "tests/Healthbars/support/fake_buff_extension.lua")
	Fixture = Fixture or dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua")
	Parity = Parity or dofile(t.root .. "tests/Healthbars/support/status_parity.lua")
	Scenarios = Scenarios or dofile(t.root .. "tests/Healthbars/support/status_scenarios.lua").load(t)
end

-- The status parity pair's per-enemy defaults (support/status_parity.lua): both categories on.
local SCENARIO_FEATURES = { enabled = true, show_healthbar = true, show_damage_numbers = false, show_dps = false,
	show_info_label = false, info_label_content = "armour_type", show_dots = true, show_debuffs = true }

-- A twin for the options of a status scenario (support/status_parity.lua's Pair.new): the mod's
-- defaults with the scenario's settings, its features over the pair's, its breed (the pair's
-- Flak-armoured executor by default), its buff extension's options and first buffs, and its phases
-- handed out first on both sides. In full mode (the default) it compares the visibility and the
-- texts as well as the states and slots; options.mode = "state" compares the states and slots alone.
local function status_twin(t, options, client, sources)
	status_support(t)
	options = options or {}

	local fake_options = { templates = Fixture.templates }

	for k, v in pairs(options.fake or {}) do
		fake_options[k] = v
	end

	local fake = Fake.new(fake_options)

	if options.before then
		options.before(fake)
		fake:update(0)
	end

	local settings, features = {}, {}

	for k, v in pairs(Parity.defaults(t)) do
		settings[k] = v
	end

	for k, v in pairs(options.settings or {}) do
		if v == Parity.UNSET then
			settings[k] = nil
		else
			settings[k] = v
		end
	end

	for k, v in pairs(SCENARIO_FEATURES) do
		features[k] = v
	end

	for k, v in pairs(options.features or {}) do
		features[k] = v
	end

	local twin = new_twin(t, {
		settings = settings,
		features = features,
		breed = options.breed or Parity.BREEDS.executor,
		fake = fake,
		no_buffs = options.no_buffs,
		full_debug = options.full_debug,
		max_health = options.max_health,
		damage = options.damage,
		shield = options.shield,
		client = client,
		mode = options.mode or "full",
		seed = 5,
		sources = sources,
		bar_width = options.bar_width,
		apart = options.apart,
	})

	for _ = 1, options.phases or 0 do
		twin.d.module.get_status().next_phase()
		twin.st.next_phase()
	end

	return twin
end

-- One event of a status scenario (support/status_parity.lua's Pair:apply) at time `now`, on the
-- twin's buff extension and both sides. The boss bars' events and those of boss units of their own
-- concern neither the marker nor the record. Returns false for an event the twin has no counterpart
-- of.
local function apply_status_event(twin, event, now)
	local kind = event[1]
	local fake, d = twin.fake, twin.d

	if event.unit or kind == "boss_offset" or kind == "boss_hide" or kind == "boss_target" then
		return true
	elseif kind == "add" then
		fake:add(event[2], now, event[3], event[4])
	elseif kind == "add_duration" then
		fake:add_duration(event[2], event[3])
	elseif kind == "keyword" then
		fake:set_keyword(event[2], event[3])
	elseif kind == "remove" then
		fake:remove(event[2], event[3])
	elseif kind == "stacks" then
		fake:set_stacks(event[2], event[3], now)
	elseif kind == "progress" then
		fake:set_progress(event[2], event[3], now)
	elseif kind == "condition" then
		fake:set_condition(event[2], event[3])
	elseif kind == "context" then
		fake:set_context(event[2], event[3], event[4])
	elseif kind == "clear" then
		fake:clear()
	elseif kind == "set" then
		twin:set(event[2], event[3] ~= Parity.UNSET and event[3] or nil)
	elseif kind == "revision" then
		-- Healthbars.lua's on_settings_reset and on_game_state_changed: a revision, then the snapshot.
		d.module.on_settings_changed()
		twin:read_settings()
	elseif kind == "feature" then
		twin:set_feature(event[2], event[3])
	elseif kind == "full_debug" then
		twin:set_full_debug(event[2])
	elseif kind == "stagger" then
		d:stagger(event[2], event[3])
	elseif kind == "damage" then
		-- With its attack report, as a hit has one: a client reads a health change at a report or
		-- every 0.1 s, the sweep a candidate's every 0.2 s (differences I3 and I4).
		d:damage(event[2])
		twin:report(event[2])
	elseif kind == "shield" then
		twin:shield(event[2])
	elseif kind == "kill" then
		twin:kill()
	elseif kind == "despawn" then
		d:despawn()
		twin.gone = true
	elseif kind == "buff_extension" then
		d:set_buff_extension(event[2] and fake or nil)
	else
		return false
	end

	return true
end

-- Whether the twin can run a scenario: one without a reload (the records keep the engine of their
-- load; a reload makes new ones). Its boss bars are left out (apply_status_event).
local function twin_scenario(scenario)
	for _, events in pairs(scenario.events or {}) do
		for i = 1, #events do
			if events[i][1] == "reload" then
				return false
			end
		end
	end

	return true
end

-- Runs a status scenario through a state-mode twin; returns the twin. A failed comparison names the
-- scenario.
local function run_status_scenario(t, scenario, client, sources)
	local twin = status_twin(t, scenario.options, client, sources)
	local dt = scenario.dt or 1 / 60
	local events = scenario.events or {}
	local ok, err = pcall(function()
		for frame = 1, scenario.frames do
			local step = type(dt) == "function" and dt(frame) or dt
			local list = events[frame]

			for i = 1, list and #list or 0 do
				t.ok(apply_status_event(twin, list[i], twin.d.t + step), "an event the twin runs")
			end

			twin:frame(step)
		end
	end)

	if not ok then
		error(scenario.name .. (scenario.seed and " (seed " .. scenario.seed .. ")" or "") ..
			(client and " (client)" or " (host)") .. ": " .. tostring(err), 0)
	end

	twin.status.promotions = twin.st.n_spromotions
	twin.status.windows = twin.st.n_swindows

	return twin
end

-- The status scenarios with frames of a marker state and no entry on Path R's side (status.apart), and
-- how many; every other scenario has none. In this one the breed goes off after the marker's first
-- update: Path R's revision step lets the candidate go, and the marker's update in that frame flags
-- it for removal and returns, its state still there (HealthbarMarker.lua's update_function).
local STATUS_APART = { ["H settings and full debug while the boss bars resolve them"] = 1 }

local function status_totals(totals, twin)
	for k, v in pairs(twin.status) do
		totals[k] = (totals[k] or 0) + v
	end

	totals.runs = (totals.runs or 0) + 1
end

tests[#tests + 1] = { "Path R's poll phases: the twin's counter gives Status.next_phase's, at both schedules", function(t)
	for _, schedule in ipairs({ "staggered", "legacy" }) do
		-- A fresh load of the engine, through the twin's marker file.
		local env = t.Env.new({ settings = {} })

		env.mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")

		for _, name in ipairs({ "_stagger_end_times", "_estimated_stagger_start_times", "_estimated_stagger_states" }) do
			env.mod[name] = {}
		end

		local Status = env:load("tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua").get_status()
		local counter = phase_counter(Status)

		t.eq(Status.set_schedule(schedule), true)

		for k = 1, 200 do
			local a, b = counter(), Status.next_phase()

			t.ok(a == b, string.format("%s, phase %d: %.17g vs %.17g", schedule, k, a, b))
		end
	end
end }

for _, client in ipairs({ false, true }) do
	local where = client and "client" or "host"

	tests[#tests + 1] = { "R3 twin: the records' status states, slots and visibility match the marker's over the status scenarios (" ..
		where .. ")", function(t)
		t.need_game_source()
		status_support(t)

		local totals, skipped = {}, 0

		for _, group in ipairs({ Scenarios.group_a(t), Scenarios.group_b(t), Scenarios.group_c(t), Scenarios.group_d(t),
			Scenarios.group_e(t), Scenarios.group_f(t), Scenarios.group_g(t), Scenarios.group_h(t) }) do
			for i = 1, #group do
				local scenario = group[i]

				if twin_scenario(scenario) then
					local twin = run_status_scenario(t, scenario, client)

					t.eq(twin.status.apart, STATUS_APART[scenario.name] or 0, scenario.name .. " (" .. where ..
						"): frames of a marker state with no entry on Path R's side")
					status_totals(totals, twin)
				else
					skipped = skipped + 1
				end
			end
		end

		t.ok(totals.runs > 100, "scenarios run: " .. totals.runs .. " (" .. skipped .. " left out)")
		t.ok(totals.frames > 20000 and totals.shown > 10000 and totals.slots > 8000 and totals.polls > 3000,
			string.format("frames with a state %d, with an indicator %d, with slots %d, with a poll %d", totals.frames,
				totals.shown, totals.slots, totals.polls))
		-- The indicators' part of the visibility: records visible through an indicator alone (with a
		-- label among them), last indicators' ends under an open window and after it, Path R's promotions
		-- and windows by a poll.
		t.ok(totals.only > 10000 and totals.labels > 3000 and totals.kept > 100 and totals.promotions > 50 and
			totals.windows > 500, string.format("frames visible through an indicator alone %d, with a label %d; " ..
			"ends under an open window %d, fades %d, poll promotions %d, poll windows %d", totals.only, totals.labels,
			totals.kept, totals.fades, totals.promotions, totals.windows))
	end }

	tests[#tests + 1] = { "R3 twin: random status fights match the marker (" .. where .. ")", function(t)
		t.need_game_source()
		status_support(t)

		local totals = {}

		for _, scenario in ipairs(Scenarios.fuzz(t, 40, 400, client and 5001 or 4001)) do
			if twin_scenario(scenario) then
				status_totals(totals, run_status_scenario(t, scenario, client))
			end
		end

		t.ok(totals.runs >= 30, "runs: " .. totals.runs)
		t.eq(totals.apart, 0, "frames of a marker state with no entry on Path R's side")
		t.ok(totals.shown > 5000 and totals.polls > 1500, string.format("frames with an indicator %d, with a poll %d",
			totals.shown, totals.polls))
		t.ok(totals.only > 1000 and totals.labels > 500 and totals.kept > 0 and totals.promotions > 20 and
			totals.windows > 1000, string.format("frames visible through an indicator alone %d, with a label %d; " ..
			"ends under an open window %d, fades %d, poll promotions %d, poll windows %d", totals.only, totals.labels,
			totals.kept, totals.fades, totals.promotions, totals.windows))
	end }
end

-- The label's row with indicators showing (the global switch, the feature, full debug without a
-- settings revision), a hidden HUD (neither side updates; the timers stand), off-screen stretches, and
-- the buff extension taken away and given back, on a host and a client.
tests[#tests + 1] = { "R3 twin: the label row, full debug, a hidden HUD, off screen and no buff extension", function(t)
	t.need_game_source()

	for _, client in ipairs({ false, true }) do
		local twin = status_twin(t, { features = { show_info_label = true }, settings = { show_armour_type = true,
			skullcrusher_display = "time" } }, client)
		local fake = twin.fake

		fake:add("bleed", 0, 3)
		fake:add("increase_damage_received_while_staggered", 0, 2)
		fake:add("rending_debuff", 0, 4)
		twin:run(0.5)
		twin:set("show_armour_type", false)
		twin:run(0.3)
		twin:set_full_debug(true)
		twin:run(0.3)
		twin:set_feature("show_info_label", false)
		twin:run(0.3)
		twin:set_full_debug(false)
		twin:run(0.3)
		twin:set_feature("show_info_label", true)
		twin:set("show_armour_type", true)
		twin:run(0.2)
		twin:hidden(0.75)
		twin:run(0.4)
		twin:offscreen(1, true)
		fake:add("bleed", twin.d.t, 2)
		twin:run(0.4)
		twin.d:set_buff_extension(nil)
		twin:run(0.5)
		twin.d:set_buff_extension(fake)
		fake:remove("bleed", 5)
		twin:run(0.5)
		t.ok(twin.status.frames > 200 and twin.status.shown > 200 and twin.status.polls > 30,
			string.format("frames %d, shown %d, polls %d", twin.status.frames, twin.status.shown, twin.status.polls))
	end
end }

-- Several markers of one template in one environment (support/marker_driver.lua's add_marker), the
-- same enemies on Path R's side, updated in the order the world-marker element added them. Six
-- enemies come in one frame: the third dies before its first update (its marker makes a state, a
-- burn on Path R's side), the fifth leaves the game (no update, no state); four more later, the second
-- of them dead at once. Every live enemy's state must have its marker's poll timer and due ticks in
-- every frame, at both schedules.
tests[#tests + 1] = { "R3 state twin: births and burns give Path R's states their markers' phases, at both schedules", function(t)
	t.need_game_source()

	for _, schedule in ipairs({ "staggered", "legacy" }) do
		local twin = status_twin(t, { settings = { bleed = true }, mode = "state" }, false)
		local d, G, Records, st = twin.d, twin.G, twin.Records, twin.st
		local extra = {}
		local compared = 0

		d.module.get_status().set_schedule(schedule)
		twin.fake:add("bleed", 0, 2)

		local function add(unit)
			extra[#extra + 1] = { unit = unit, marker = d:add_marker(unit) }
			Records.spawn(st, unit, d.health_extension, d.features, false, d.breed)
		end

		local function frame()
			local dt = twin:next_dt()

			twin:frame(dt)

			for i = 1, #extra do
				local x = extra[i]

				if G.ALIVE[x.unit] and not x.marker.remove then
					d:update_marker(x.marker, dt)

					local e = Records.entry(st, x.unit)
					local hm = x.marker.healthbars_status

					if e and hm and G.HEALTH_ALIVE[x.unit] then
						local where = schedule .. ", frame " .. twin.frame_count .. ", " .. x.unit

						t.ok(e.status, where .. ": a state")
						t.eq(Records.status_timer(st, e), hm.timer, where .. ": timer")
						t.eq(e.status.polls, hm.polls, where .. ": polls")
						t.eq(e.status.n, hm.n, where .. ": n")
						compared = compared + 1
					end
				end
			end
		end

		for _ = 1, 5 do
			frame()
		end

		for i = 1, 6 do
			add("extra_" .. i)
		end

		G.HEALTH_ALIVE.extra_3 = nil
		G.ALIVE.extra_5 = nil
		G.HEALTH_ALIVE.extra_5 = nil

		for _ = 1, 30 do
			frame()
		end

		for i = 7, 10 do
			add("extra_" .. i)
		end

		G.HEALTH_ALIVE.extra_8 = nil

		for _ = 1, 60 do
			frame()
		end

		t.eq(st.n_burns, 2, schedule .. ": the two deaths before a first update")
		t.ok(compared >= 500, schedule .. ": states compared: " .. compared)
	end
end }

-- D2: the status engine's short path for an enemy with nothing on it (HealthbarsStatus.lua's poll),
-- on both renderers. From an untouched enemy: Stagger without buffs and its end, a keyword buff that
-- names Electrocuted, then the keyword without a buff (as the extension's keywords are read in every
-- poll) and its end, and a buff without keywords and its end. `variant`: "default" (the extension's
-- raw fields), "no_buffs_field" (the list through buffs()) or "hidden" (no extension field: the
-- getters). Each renderer's state is checked against what it must show, on top of the twin's own
-- comparison of the two in every frame, and the engine's counters, which both share, against their
-- due ticks. Returns the problems found ({ marker = {...}, record = {...}, counters = {...} }) and
-- the twin.
local function quiet_twin(t, variant, sources)
	local twin = status_twin(t, { settings = { stagger = true }, mode = "state",
		fake = variant == "hidden" and { hide_fields = true } or nil }, false, sources)
	local d, fake = twin.d, twin.fake
	local Status = d.module.get_status()
	local counters = Status.counters
	local polls, fallbacks = counters.polls, counters.fallbacks
	local problems = { marker = {}, record = {}, counters = {} }
	local electrocuted
	local extra = {}
	local rebuild = fake.rebuild_keywords

	for i = 1, Status.COUNT do
		if Status.IDS[i] == "electrocuted" then
			electrocuted = i
		end
	end

	if variant == "no_buffs_field" then
		fake._buffs = nil
	end

	-- Keywords no buff of the fake gives, kept through its updates.
	fake.rebuild_keywords = function(self)
		rebuild(self)

		for keyword in pairs(extra) do
			self.__keywords[keyword] = true
		end
	end

	local function expect(label, ids, name)
		local e = twin:entry()
		local states = { marker = d.marker.healthbars_status, record = e and e.status }

		for _, side in ipairs({ "marker", "record" }) do
			local s, list = states[side], problems[side]

			if not s then
				list[#list + 1] = label .. ": no state"
			else
				local active = {}

				for k = 1, s.n do
					active[k] = Status.IDS[s.list[k]]
				end

				active = table.concat(active, ",")

				if active ~= ids then
					list[#list + 1] = string.format("%s: %q instead of %q", label, active, ids)
				elseif s.n == 0 and s.sig_n ~= 0 then
					list[#list + 1] = label .. ": the signature still holds " .. s.sig_n
				elseif name ~= nil and s.name[electrocuted] ~= name then
					list[#list + 1] = string.format("%s: named %s instead of %s", label, tostring(s.name[electrocuted]),
						tostring(name))
				end
			end
		end
	end

	twin:run(0.5)
	expect("untouched", "")
	d:stagger("end", 1)
	twin:run(0.2)
	expect("Stagger", "stagger")
	twin:run(1)
	expect("Stagger ended", "")
	fake:add("shock_effect", d.t)
	twin:run(0.2)
	expect("a keyword buff", "electrocuted", "shock_effect")
	fake:remove("shock_effect")
	extra.electrocuted = true
	fake:rebuild_keywords()
	twin:run(0.2)
	expect("the keyword without a buff", "electrocuted", false)
	extra.electrocuted = nil
	fake:rebuild_keywords()
	twin:run(0.2)
	expect("the keyword ended", "")
	fake:add("increase_damage_received_while_staggered", d.t, 2)
	twin:run(0.2)
	expect("a buff without keywords", "skullcrusher")
	fake:remove("increase_damage_received_while_staggered", 2)
	twin:run(0.2)
	expect("the buff ended", "")

	-- Every due tick of either renderer polls (the unit has its buff extension throughout); each
	-- poll reads the list through buffs() without the _buffs field, and also the keywords through
	-- has_any_keyword() without the _keywords field (the executor: Electrocuted alone).
	local e = twin:entry()
	local ticks = d.marker.healthbars_status.polls + (e and e.status and e.status.polls or 0)
	local polled = counters.polls - polls
	local per_poll = variant == "hidden" and 2 or variant == "no_buffs_field" and 1 or 0

	if polled ~= ticks then
		problems.counters[#problems.counters + 1] = string.format("%d polls counted for %d due ticks", polled, ticks)
	end

	if counters.fallbacks - fallbacks ~= per_poll * ticks then
		problems.counters[#problems.counters + 1] = string.format("%d fallbacks counted for %d due ticks",
			counters.fallbacks - fallbacks, ticks)
	end

	return problems, twin
end

tests[#tests + 1] = { "R3 state twin: an enemy with nothing on it, through the engine's short path on both renderers (D2)",
	function(t)
	t.need_game_source()

	for _, variant in ipairs({ "default", "no_buffs_field", "hidden" }) do
		local problems, twin = quiet_twin(t, variant)

		for _, side in ipairs({ "marker", "record", "counters" }) do
			t.eq(problems[side][1], nil, variant .. ", " .. side)
		end

		t.ok(twin.status.polls > 20 and twin.status.shown > 50, string.format("%s: frames with a poll %d, with an indicator %d",
			variant, twin.status.polls, twin.status.shown))
	end
end }

tests[#tests + 1] = { "the R3 state twin catches the planted defects of the engine's short path on both renderers (D2)",
	function(t)
	t.need_game_source()

	local Mutants = dofile(t.root .. "tests/Healthbars/support/status_mutants.lua")
	local runs = 0

	for _, mutant in ipairs(Mutants.QUIET) do
		if mutant.twin then
			local sources = Mutants.sources(t, mutant)
			local found = {}

			for _, variant in ipairs({ "default", "no_buffs_field", "hidden" }) do
				local problems = quiet_twin(t, variant, sources)

				for side, list in pairs(problems) do
					found[side] = found[side] or #list > 0
				end
			end

			if mutant.twin == "both" then
				t.ok(found.marker and found.record, mutant.name .. ": caught on both renderers")
			else
				t.ok(found.counters, mutant.name .. ": caught in the counters")
			end

			runs = runs + 1
		end
	end

	t.ok(runs >= 9, "mutants run: " .. runs)
end }

-- ---------------------------------------------------------------------------
-- R3: debuffs and Stagger keep records visible
-- ---------------------------------------------------------------------------

-- A full-mode status twin whose buffs last until the case removes them (the fake's expire = false),
-- with Bleed (a DoT), Skullcrusher (a debuff) and the info label (the armour type) on; options.settings
-- and options.features are added, options.shield is the enemy's.
local VIS_DEBUFF = "increase_damage_received_while_staggered"

local function vis_twin(t, client, sources, options)
	options = options or {}

	local settings, features = { bleed = true, skullcrusher = true, show_armour_type = true }, { show_info_label = true }

	for k, v in pairs(options.settings or {}) do
		settings[k] = v
	end

	for k, v in pairs(options.features or {}) do
		features[k] = v
	end

	return status_twin(t, { settings = settings, features = features, fake = { expire = false }, shield = options.shield },
		client, sources)
end

local function run_until_candidate(twin, max_seconds)
	twin:run_until(function(tw)
		return tw:entry().state == tw.Records.CAND
	end, max_seconds or 9)
end

-- The cases, each run on the host and a client; a planted defect runs one of them again
-- (VIS_DEFECTS). Every frame the twin compares both sides (Twin:compare_status, Twin:compare).
local VIS = {}

-- A debuff on an enemy never hit: its first poll promotes the candidate and opens the window, which
-- stands while the debuff is active; a DoT that comes opens it again. The end: the healthbar in full for
-- the window the end's poll opened, one fade of 0.35 s, then the quiet second and the candidates.
VIS.appear_change_end = function(t, client, sources)
	local twin = vis_twin(t, client, sources)
	local fake, Records, st = twin.fake, twin.Records, twin.st

	twin:run(0.3)
	t.eq(twin:entry().state, Records.CAND, "an enemy never hit is a candidate")
	fake:add(VIS_DEBUFF, twin.d.t, 2)
	twin:run(0.3)

	local e = twin:entry()

	t.eq(e.state, Records.REC, "the poll that found the debuff promoted it")
	t.eq(st.n_spromotions, 1)
	t.eq(st.n_swindows, 1)
	twin:run(2)
	t.eq(e.window, 5, "the window stands while the debuff is active")
	fake:add("bleed", twin.d.t, 3)
	twin:run(1)
	t.eq(st.n_swindows, 2, "a DoT came: the window opened again")
	fake:remove(VIS_DEBUFF, 2)
	fake:remove("bleed", 3)

	local t_end, t_fade, t_gone
	local vis = 1

	twin:run_until(function(tw)
		local x, now = tw:entry(), tw.d.t

		if x.state ~= Records.REC then
			return true
		end

		if not x.g_act then
			t_end = t_end or now

			if x.vis < 1 then
				t_fade = t_fade or now
				t.ok(x.vis < vis or x.vis == 0, "it only gets fainter")
			end

			if x.vis == 0 then
				t_gone = t_gone or now
			end
		end

		vis = x.vis

		return false
	end, 9)
	t.near(t_fade - t_end, 5, 0.07, "in full for the window's 5 s")
	t.near(t_gone - t_fade, 0.35, 0.07, "then one fade")
	t.eq(st.n_swindows, 3, "the end's poll opened the window")
	t.eq(st.n_demotions, 1)

	return twin
end

-- A category off and on with the same debuff: the clear keeps the signature, so the debuff found
-- again is no change. The record comes back through the active indicator alone, without a window,
-- and stays while it is active; a stack more opens the window, which stands while the debuff is
-- active (the one way to see a window opened while it stands: a change opens it at 5, and it does
-- not count down), and its end opens the window again.
VIS.category_off_on = function(t, client, sources)
	local twin = vis_twin(t, client, sources, { features = { show_dots = false } })
	local fake, Records, st = twin.fake, twin.Records, twin.st

	fake:add(VIS_DEBUFF, 0, 2)
	twin:run(0.5)
	t.eq(twin:entry().state, Records.REC)
	twin:set_feature("show_debuffs", false)
	twin:run(0.15)
	t.eq(st.n_lane, 0, "no category: the clear closed the gate")
	t.eq(twin:entry().had, false)
	t.ok(twin:entry().window > 4.5 and twin:entry().vis == 1, "in full: the window goes on from where it stood")
	run_until_candidate(twin)
	t.eq(st.n_swindows, 1, "the clear is no change")

	twin:set_feature("show_debuffs", true)
	twin:run(0.3)

	local e = twin:entry()

	t.eq(e.state, Records.REC, "the active debuff promoted it")
	t.eq(st.n_spromotions, 2)
	t.eq(st.n_swindows, 1, "no window: the same debuff is no change")
	t.eq(e.window, -1)
	twin:run(2.5)
	t.eq(e.state, Records.REC, "kept while the debuff is active")
	t.eq(st.n_gonly, 1, "visible through the debuff alone")
	-- A stack more while it is active: a change, which opens the window, and the window stands.
	fake:add(VIS_DEBUFF, twin.d.t, 1)
	twin:run(0.3)
	t.eq(st.n_swindows, 2, "the stack change opened the window")
	twin:run(1)
	t.eq(e.window, 5, "and it stands while the debuff is active")
	fake:remove(VIS_DEBUFF, 3)
	twin:run(0.3)
	t.eq(st.n_swindows, 3, "its end opened the window")
	run_until_candidate(twin)

	return twin
end

-- A kind's toggle with indicators showing: the next poll finds the list without it, against a
-- signature with it, and opens the window; the last one off empties the list, and the healthbar fades
-- once that window is over. The kind back on finds its debuff again: a change.
VIS.kind_toggle = function(t, client, sources)
	local twin = vis_twin(t, client, sources)
	local fake, Records, st = twin.fake, twin.Records, twin.st

	fake:add(VIS_DEBUFF, 0, 2)
	fake:add("bleed", 0, 2)
	twin:run(1)
	t.eq(st.n_swindows, 1)
	twin:set("skullcrusher", false)
	twin:run(0.3)
	t.eq(st.n_swindows, 2, "Skullcrusher off: a change")
	twin:set("bleed", false)
	twin:run(0.3)
	t.eq(st.n_swindows, 3, "Bleed off: a change")
	t.eq(twin:entry().g_act, false)
	run_until_candidate(twin)
	twin:set("skullcrusher", true)
	twin:run(0.3)
	t.eq(twin:entry().state, Records.REC, "promoted again")
	t.eq(st.n_swindows, 4)

	return twin
end

-- A category off while no window is open: the last indicator's end is no change, which opens none, so the
-- fade starts in that frame and runs once. The category on again during the fade: in full in the frame
-- that finds the debuff, still without a window.
VIS.window_over = function(t, client, sources)
	local twin = vis_twin(t, client, sources, { features = { show_dots = false } })
	local fake, st = twin.fake, twin.st

	fake:add(VIS_DEBUFF, 0, 2)
	twin:run(0.5)
	twin:set_feature("show_debuffs", false)
	run_until_candidate(twin)
	twin:set_feature("show_debuffs", true)
	twin:run(1)

	local e = twin:entry()

	local function last_goes()
		t.ok(e.g_act and e.vis == 1 and e.window == -1, "visible through the debuff alone, its window over")
		twin:set_feature("show_debuffs", false)
		twin:run_until(function()
			return not e.had
		end, 0.2)
		t.ok(e.vis < 1 and e.vis > 0.85, "the fade starts in the frame of its end: " .. e.vis)
	end

	last_goes()
	twin:run(0.1)
	twin:set_feature("show_debuffs", true)
	twin:run_until(function()
		return e.g_act
	end, 0.2)
	t.eq(e.vis, 1, "in full in the frame that found it again")
	twin:run(0.5)
	last_goes()

	local from = twin.d.t

	twin:run_until(function()
		return e.vis == 0
	end, 0.5)
	t.near(twin.d.t - from, 0.35, 0.07, "one fade")
	run_until_candidate(twin, 1.2)
	t.eq(st.n_swindows, 1, "no window but the first")

	return twin
end

-- What opens the window during the fade-out shows the healthbar in full in that frame: a hit, a heal and a
-- shield change, each with its report, and a debuff at the poll that finds it. After each the window runs
-- its whole time before the next fade.
VIS.fade_refilled = function(t, client, sources)
	local twin = vis_twin(t, client, sources, { shield = { 100, 100 } })
	local fake = twin.fake

	twin:run(0.3)
	twin:hit(400)
	twin:frame()

	local e = twin:entry()

	local function halfway()
		local from = twin.d.t

		twin:run_until(function()
			return e.vis < 0.5
		end, 6)
		t.ok(e.vis > 0 and twin.d.t - from > 5, "halfway through the fade")
	end

	for _, event in ipairs({ "hit", "heal", "shield" }) do
		halfway()

		if event == "hit" then
			twin:hit(100)
		elseif event == "heal" then
			twin:heal(200)
			twin:report()
		else
			twin:shield(60)
			twin:report()
		end

		twin:frame()
		t.eq(e.vis, 1, "in full in the frame of the " .. event)
	end

	halfway()
	fake:add(VIS_DEBUFF, twin.d.t, 2)
	twin:run_until(function()
		return e.g_act
	end, 0.15)
	t.eq(e.vis, 1, "in full in the frame that found the debuff")
	fake:remove(VIS_DEBUFF, 2)
	halfway()
	run_until_candidate(twin)

	return twin
end

-- An enemy whose healthbar is off, never hit: its record shows its label and indicators alone. The last
-- indicator's end leaves the label in full for the window, another indicator comes under it, and after its
-- end the label fades once; one more comes during that fade.
VIS.only_indicators = function(t, client, sources)
	local twin = vis_twin(t, client, sources, { features = { show_healthbar = false } })
	local fake, st = twin.fake, twin.st

	twin:run(0.3)

	local e = twin:entry()

	local function comes(name)
		fake:add(name, twin.d.t, 2)
		twin:run_until(function()
			return e.g_act
		end, 0.2)
		t.eq(e.vis, 1, "in full with " .. name)
	end

	comes(VIS_DEBUFF)
	twin:run(1)
	fake:remove(VIS_DEBUFF, 2)
	twin:run(2)
	t.ok(not e.g_act and e.window > 2.9 and e.vis == 1 and not e.bar_on, "the label in full after the end")
	comes("bleed")
	fake:remove("bleed", 2)
	twin:run_until(function()
		return e.vis < 0.7
	end, 5.5)
	comes(VIS_DEBUFF)
	fake:remove(VIS_DEBUFF, 2)
	run_until_candidate(twin)
	t.eq(st.n_demotions, 1)
	t.ok(twin.drawn.bar == 0 and twin.numbers.labels > 0, "compared with the label alone")

	return twin
end

-- A kill during the fade-out: the corpse shows in full from that frame on, for the post-kill time or, without
-- one, until its bar has emptied.
local function vis_death_in_fade(t, client, sources, post_kill)
	local twin = vis_twin(t, client, sources, { settings = { post_kill_display_duration = post_kill, show_dps = false } })

	twin:run(0.3)
	twin:hit(400)
	twin:frame()

	local e = twin:entry()

	twin:run_until(function()
		return e.vis < 0.5
	end, 6)
	t.ok(e.vis > 0)
	twin:kill()
	twin:frame()
	t.ok(e.dying and e.vis == 1, "in full in the kill's frame")
	twin:run_to_removal(3)

	return twin
end

VIS.death_in_fade = function(t, client, sources)
	return vis_death_in_fade(t, client, sources, 2)
end

VIS.death_in_fade_pk0 = function(t, client, sources)
	return vis_death_in_fade(t, client, sources, 0)
end

-- A debuffed record killed at a post-kill time and DPS report: the corpse is polled while its post-kill
-- UI shows; a debuff that comes and one that goes in that time set `had` as the marker does. Without
-- either the marker goes once its bar has emptied, the debuff keeping it visible until then.
local function vis_death(t, client, sources, post_kill, dps)
	local twin = vis_twin(t, client, sources, {
		settings = { post_kill_display_duration = post_kill, show_dps = dps, dps_report_duration = 3 },
		features = { show_dps = dps },
	})
	local fake = twin.fake

	local function run(seconds)
		local stop = twin.d.t + seconds

		while twin.d.t < stop and not twin.removed_frame do
			twin:frame()
		end
	end

	fake:add(VIS_DEBUFF, 0, 2)
	twin:run(0.5)
	twin:hit(300)
	twin:run(0.5)
	twin:kill()
	run(0.4)
	fake:add("bleed", twin.d.t, 2)
	run(0.4)
	fake:remove(VIS_DEBUFF, 2)
	fake:remove("bleed", 2)

	if twin.removed_frame then
		t.ok(post_kill == 0 and not dps, "removed before the post-kill and DPS times")
		twin:frame()
	else
		twin:run_to_removal(8)
	end

	return twin
end

VIS.death_pk2_dps = function(t, client, sources)
	return vis_death(t, client, sources, 2, true)
end

VIS.death_pk2 = function(t, client, sources)
	return vis_death(t, client, sources, 2, false)
end

VIS.death_pk0_dps = function(t, client, sources)
	return vis_death(t, client, sources, 0, true)
end

VIS.death_pk0 = function(t, client, sources)
	return vis_death(t, client, sources, 0, false)
end

-- An enemy never hit, with the bar, the numbers, the label and the DPS report off, killed: the
-- marker shows its corpse for the post-kill time, which can show its indicators, so the candidate is
-- kept as a dying record (death_draws). A debuff comes on the corpse.
VIS.corpse = function(t, client, sources)
	local twin = vis_twin(t, client, sources, {
		settings = { post_kill_display_duration = 2, show_dps = false, show_armour_type = false },
		features = { show_healthbar = false, show_info_label = false },
	})
	local fake, Records = twin.fake, twin.Records

	twin:run(0.3)
	t.eq(twin:entry().state, Records.CAND)
	twin:kill()
	twin:frame()
	t.eq(twin:entry().state, Records.REC, "kept for its indicators")
	twin:run(0.3)
	fake:add(VIS_DEBUFF, twin.d.t, 2)
	twin:run(0.5)
	t.eq(twin:entry().g_act, true)
	twin:run_to_removal(5)

	return twin
end

-- A numbered candidate (a number kept through frames without a draw) that a debuff makes a record again: its
-- numbers carry on as the record's and are drawn again.
VIS.numbered = function(t, client, sources)
	local twin = vis_twin(t, client, sources, {
		settings = { show_damage_numbers = true },
		features = { show_damage_numbers = true },
	})
	local Records = twin.Records

	twin:run(0.2)
	twin:hit(100)
	twin:run(0.3)
	demote_without_draw(twin)

	local drawn = twin.numbers.drawn

	twin.fake:add(VIS_DEBUFF, twin.d.t, 2)
	twin:run(0.3)
	t.eq(twin:entry().state, Records.REC, "promoted by the poll")
	t.eq(twin:entry().ni, 0, "no longer a numbered candidate")
	t.ok(twin.numbers.drawn > drawn, "its numbers drawn again")
	twin:run(1)

	return twin
end

-- Stagger on an enemy never hit: the host's end time, then the blackboard's count alone; each
-- promotes the candidate, and its end opens the window.
VIS.stagger = function(t, client, sources)
	local twin = vis_twin(t, client, sources, { settings = { stagger = true } })
	local d, Records, st = twin.d, twin.Records, twin.st

	twin:run(0.3)

	if not client then
		d:stagger("end", 1.2)
		twin:run(0.4)
		t.eq(twin:entry().state, Records.REC, "the host's stagger promoted it")
		run_until_candidate(twin)
	end

	d:stagger("blackboard", 1)
	twin:run(0.4)
	t.eq(twin:entry().state, Records.REC, "the blackboard's stagger promoted it")
	twin:run(0.6)
	d:stagger("blackboard", false)
	run_until_candidate(twin)
	t.eq(st.n_spromotions, client and 1 or 2)

	return twin
end

local VIS_ORDER = { "appear_change_end", "category_off_on", "kind_toggle", "death_pk2_dps", "death_pk2", "death_pk0_dps",
	"death_pk0", "corpse", "numbered", "stagger", "window_over", "fade_refilled", "only_indicators", "death_in_fade",
	"death_in_fade_pk0" }

for _, client in ipairs({ false, true }) do
	tests[#tests + 1] = { "R3 twin: debuffs and Stagger keep records visible as the markers keep their widgets (" ..
		(client and "client" or "host") .. ")", function(t)
		t.need_game_source()

		local totals = {}

		for _, name in ipairs(VIS_ORDER) do
			local ok, twin = pcall(VIS[name], t, client)

			if ok then
				twin.status.promotions = twin.st.n_spromotions
				twin.status.windows = twin.st.n_swindows
				status_totals(totals, twin)
			else
				t.fail(name .. ": " .. tostring(twin))
			end
		end

		t.ok(totals.only > 400 and totals.kept >= 10 and totals.fades == 2 and totals.labels > 400 and
			totals.promotions >= 10, string.format("frames visible through an indicator alone %d, last indicators' ends " ..
			"under an open window %d, fades %d, label frames %d, poll promotions %d", totals.only or 0, totals.kept or 0,
			totals.fades or 0, totals.labels or 0, totals.promotions or 0))
	end }
end

-- Hits, heals and shield changes (each with its report), debuffs that come and go, both categories off and
-- on, which opens no window, and stretches of up to 7 s, in which a window runs out and a fade begins or ends.
local function random_ends(t, seed, client)
	local rng = 7919 * seed + (client and 1 or 0)

	local function random(n)
		rng = rng * 16807 % 2147483647

		return rng % n + 1
	end

	local twin = vis_twin(t, client, nil, { shield = { 100, 100 } })
	local fake = twin.fake
	local names = { VIS_DEBUFF, "bleed" }
	local held = {}
	local shown = true

	twin:run(0.2)

	for _ = 1, 14 do
		local op = random(9)

		if op == 1 then
			twin:hit(random(80))
		elseif op == 2 then
			twin:heal(random(80))
			twin:report()
		elseif op == 3 then
			twin:shield(random(100))
			twin:report()
		elseif op <= 6 then
			local name = names[random(2)]

			if held[name] then
				fake:remove(name, 2)
			else
				fake:add(name, twin.d.t, 2)
			end

			held[name] = not held[name]
		else
			shown = not shown
			twin:set_feature("show_dots", shown)
			twin:set_feature("show_debuffs", shown)
		end

		-- Every second wait ends around the end of a window.
		twin:run(random(2) == 1 and random(20) * 0.1 or 4.9 + random(12) * 0.05)
	end

	return twin
end

tests[#tests + 1] = { "random hits, heals, debuffs and their ends around the fade-out match the marker", function(t)
	t.need_game_source()

	for _, client in ipairs({ false, true }) do
		local totals = {}

		for seed = 1, 40 do
			local ok, twin = pcall(random_ends, t, seed, client)

			if ok then
				status_totals(totals, twin)
			else
				t.fail("seed " .. seed .. (client and " (client)" or " (host)") .. ": " .. tostring(twin))
			end
		end

		t.ok(totals.kept > 40 and totals.fades >= 3, string.format("last indicators' ends under an open window %d, fades %d",
			totals.kept or 0, totals.fades or 0))
	end
end }

-- Runs fn(...) without the intended difference `skip` of the marker's file in every twin it builds; with
-- `count`, the frames in which the marker faded under an open window are counted, not compared. Returns what
-- pcall does.
local function without_correction(skip, count, fn, ...)
	local original = new_twin

	new_twin = function(t, options)
		options.skip_correction, options.count_blinks = skip, count

		return original(t, options)
	end

	local ok, result = pcall(fn, ...)

	new_twin = original

	return ok, result
end

-- The same with the marker's own fade.
local function with_own_fade(count, fn, ...)
	return without_correction("fade_after_window", count, fn, ...)
end

-- 998ccc2's file on disk has none of them: each case runs again without the difference it shows.
tests[#tests + 1] = { "each intended difference of the marker file applies exactly once and is needed: without it its cases fail", function(t)
	t.need_game_source()

	local Corrections = dofile(t.root .. "tests/Healthbars/support/oracle_corrections.lua")

	t.eq(Corrections.MARKER_PATH, MARKER_PATH)

	for _, correction in ipairs(Corrections.MARKER_LIST) do
		local cases = 0

		for name in correction.scenarios:gmatch("[%w_]+") do
			cases = cases + 1

			for _, client in ipairs({ false, true }) do
				local ok, err = without_correction(correction.name, false, CASES[name] or VIS[name], t, client)

				t.ok(not ok and tostring(err):find(": frame %d+ %(t = ") ~= nil, correction.name .. ", " .. name ..
					": the twin's comparison fails without it: " .. tostring(err))
			end
		end

		t.ok(cases > 0, correction.name .. ": a case that shows it")
	end
end }

-- A hit whose window runs out, with nothing in its fade.
local function plain_fade(t, client)
	local twin = vis_twin(t, client)

	twin:run(0.3)
	twin:hit(400)
	twin:frame()
	run_until_candidate(twin)

	return twin
end

tests[#tests + 1] = { "the correction of the marker's fade is needed for an indicator's end and for a hit, or a kill without a post-kill time, during the fade-out, and nowhere else", function(t)
	t.need_game_source()

	for _, client in ipairs({ false, true }) do
		local where = client and "client" or "host"

		for _, name in ipairs({ "appear_change_end", "category_off_on", "fade_refilled", "only_indicators", "death_in_fade_pk0" }) do
			local ok, err = with_own_fade(false, VIS[name], t, client)

			t.ok(not ok and tostring(err):find(": frame %d+ %(t = [%d.]+%): alpha: ") ~= nil, name .. " (" .. where ..
				"): fails in the marker's strength without it: " .. tostring(err))
		end

		for name, case in pairs({ plain_fade = plain_fade, corpse = VIS.corpse, death_in_fade = VIS.death_in_fade }) do
			local ok, err = with_own_fade(false, case, t, client)

			t.ok(ok, name .. " (" .. where .. "): the same without it: " .. tostring(err))
		end
	end
end }

-- Beside the marker with its own fade, every frame is the same but those in which it fades under an open window: so
-- the window, and the frame in which the healthbar goes for good, are the marker's.
tests[#tests + 1] = { "the healthbar goes in the same frame as the marker with its own fade; only the fades under an open window are gone", function(t)
	t.need_game_source()

	for _, client in ipairs({ false, true }) do
		local where = client and "client" or "host"
		local blinks = {}

		for _, name in ipairs(VIS_ORDER) do
			local ok, twin = with_own_fade(true, VIS[name], t, client)

			t.ok(ok, name .. " (" .. where .. "): " .. tostring(not ok and twin))
			blinks[name] = ok and twin.blinks
		end

		local ok, twin = with_own_fade(true, plain_fade, t, client)

		t.ok(ok and twin.blinks == 0, "a plain fade (" .. where .. "): " .. tostring(not ok and twin))

		-- A fade of 0.35 s has 10 frames at least; the kill's ends with the corpse.
		for name, least in pairs({ appear_change_end = 10, category_off_on = 20, kind_toggle = 10, stagger = 10,
			window_over = 10, fade_refilled = 20, only_indicators = 20, death_in_fade_pk0 = 1 }) do
			t.ok((blinks[name] or 0) >= least, name .. " (" .. where .. "): frames in which the marker faded: " ..
				tostring(blinks[name]))
		end
	end

	-- The scripted fight, with a hit during its fade-out, and random ones.
	local ok, twin = with_own_fade(true, matrix_case, t, 3, 2, true, 3, true, true, false)

	t.ok(ok and twin.blinks > 5, "the scripted fight: " .. tostring(not ok and twin))

	for _, client in ipairs({ false, true }) do
		local blinks = 0

		for seed = 1, 40 do
			local ran, result = with_own_fade(true, random_ends, t, seed, client)

			t.ok(ran, "seed " .. seed .. (client and " (client): " or " (host): ") .. tostring(not ran and result))
			blinks = blinks + (ran and result.blinks or 0)
		end

		t.ok(blinks > 500, (client and "client" or "host") .. ": frames in which the marker faded: " .. blinks)
	end
end }

-- The window's part of the visibility in HealthbarsRecords.lua, and the same with the marker's own rule: a
-- fade that has begun runs on under the open window.
local UNDER_WINDOW = "\t\t\t\t\tfade = fade_duration\n\t\t\t\tend\n\n\t\t\t\tif window >= 0 then\n" ..
	"\t\t\t\t\te.window = window\n\t\t\t\t\te.fade = -1\n\t\t\t\t\tvis = 1\n\t\t\t\telse\n\t\t\t\t\te.window = -1\n"
local FADES_UNDER_WINDOW = "\t\t\t\t\tfade = window < 0 and fade_duration or fade\n\t\t\t\tend\n\n" ..
	"\t\t\t\tif window >= 0 and fade < 0 then\n\t\t\t\t\te.window = window\n\t\t\t\t\tvis = 1\n\t\t\t\telse\n" ..
	"\t\t\t\t\te.window = window >= 0 and window or -1\n"

-- Planted defects of the indicators' and the window's part of the visibility: each { name, text, planted
-- text, case } in HealthbarsRecords.lua must make its case fail on the host, in the twin's comparison of a
-- frame.
local VIS_DEFECTS = {
	{ "the window counted down while an indicator is active",
		"\t\t\t\tif not e.had then\n\t\t\t\t\tset_had(st, e, true)\n",
		"\t\t\t\te.window = e.window >= 0 and e.window - dt or e.window\n\n\t\t\t\tif not e.had then\n" ..
		"\t\t\t\t\tset_had(st, e, true)\n", "appear_change_end" },
	{ "no fade when the last indicator goes after its window",
		"\t\t\t\t\tset_had(st, e, false)\n\t\t\t\t\tfade = fade_duration\n", "\t\t\t\t\tset_had(st, e, false)\n",
		"window_over" },
	{ "a window opened by the last indicator's end alone",
		"\t\t\t\t\tset_had(st, e, false)\n\t\t\t\t\tfade = fade_duration\n",
		"\t\t\t\t\tset_had(st, e, false)\n\t\t\t\t\twindow = st.window_duration\n", "window_over" },
	{ "the last indicator's end fades the healthbar under its open window",
		UNDER_WINDOW, FADES_UNDER_WINDOW, "appear_change_end" },
	{ "a fade that a hit does not stop", UNDER_WINDOW, FADES_UNDER_WINDOW, "fade_refilled" },
	{ "a fade that the post-kill time does not stop",
		"\t\t\tif e.pk_t > 0 or e.dps_t > 0 then\n\t\t\t\te.fade = -1\n\t\t\t\tvis = 1\n",
		"\t\t\tif e.pk_t > 0 or e.dps_t > 0 then\n\t\t\t\te.fade = e.fade - dt\n\t\t\t\tvis = e.fade > 0 and e.fade / fade_duration or 1\n",
		"death_in_fade" },
	{ "no fade at the window's end",
		"\t\t\t\t\twindow = window - dt\n\t\t\t\t\tfade = fade_duration\n", "\t\t\t\t\twindow = window - dt\n",
		"appear_change_end" },
	{ "a stopped fade's rest kept under the window",
		"\t\t\t\t\te.window = window\n\t\t\t\t\te.fade = -1\n", "\t\t\t\t\te.window = window\n", "fade_refilled" },
	{ "had not followed while the post-kill time runs",
		"\t\t\t\tif status_on and e.had ~= act then\n\t\t\t\t\tset_had(st, e, act)\n",
		"\t\t\t\tif false then\n\t\t\t\t\tset_had(st, e, act)\n", "death_pk2" },
	{ "no window on a changed signature",
		"\t\tif changed then\n\t\t\topen_window(st, e, t)\n", "\t\tif false then\n\t\t\topen_window(st, e, t)\n",
		"appear_change_end" },
	{ "a window opened for a promotion by an active indicator alone",
		"\t\t\tpromote(st, e, t)\n\t\t\tst.n_spromotions = st.n_spromotions + 1\n",
		"\t\t\tpromote(st, e, t)\n\t\t\topen_window(st, e, t)\n\t\t\tst.n_spromotions = st.n_spromotions + 1\n",
		"category_off_on" },
	{ "no promotion by an active indicator without a change",
		"\t\tif e.state == CAND then\n\t\t\tpromote(st, e, t)\n\t\t\tst.n_spromotions",
		"\t\tif changed and e.state == CAND then\n\t\t\tpromote(st, e, t)\n\t\t\tst.n_spromotions", "category_off_on" },
	{ "demotion not held off while an indicator is active",
		"and t >= e.read_until and not act then", "and t >= e.read_until then", "category_off_on" },
	{ "death_draws without the indicators' term",
		"\t\t\tif combo > 0 and st.ANY[combo] then\n\t\t\t\treturn true\n",
		"\t\t\tif false then\n\t\t\t\treturn true\n", "corpse" },
	{ "the pass's status switch without the records that had an indicator",
		"st.draws_status and (st.n_lane > 0 or st.n_had > 0)", "st.draws_status and st.n_lane > 0", "category_off_on" },
	{ "a poll that promotes without the switch",
		"\tif st.draws_status and (changed or act) then\n", "\tif false and (changed or act) then\n", "numbered" },
}

tests[#tests + 1] = { "the R3 twin fails for each planted defect of the indicators' part of the visibility", function(t)
	t.need_game_source()

	local path = MOD_DIR .. "HealthbarsRecords.lua"
	local file = assert(io.open(t.root .. path, "rb"))
	local text = file:read("*a"):gsub("\r\n", "\n")

	file:close()

	for i = 1, #VIS_DEFECTS do
		local name, old, new, case = VIS_DEFECTS[i][1], VIS_DEFECTS[i][2], VIS_DEFECTS[i][3], VIS_DEFECTS[i][4]
		local first = text:find(old, 1, true)

		t.ok(first and not text:find(old, first + 1, true), name .. ": the defect's text is in the file once")

		if first then
			local planted = text:sub(1, first - 1) .. new .. text:sub(first + #old)
			local ok, err = pcall(VIS[case], t, false, { [path] = planted })

			t.ok(loadstring(planted), name .. ": the planted file compiles")

			-- Caught by the twin's comparison of a frame with the marker, not by the case's own
			-- checks of Path R's counters.
			t.ok(not ok and tostring(err):find(": frame %d+ %(t = ") ~= nil, name .. ": the " .. case ..
				" case fails in the twin's comparison: " .. tostring(err))
		end
	end
end }

-- Planted defects: each { name, file, text, planted text, case } must make its case fail on the
-- host. The text is in its file once.
local function check_defects(t, DEFECTS)
	t.need_game_source()

	local function source(path)
		local file = assert(io.open(t.root .. MOD_DIR .. path, "rb"))
		local text = file:read("*a"):gsub("\r\n", "\n")

		file:close()

		return text
	end

	for i = 1, #DEFECTS do
		local name, file, old, new, case = DEFECTS[i][1], DEFECTS[i][2], DEFECTS[i][3], DEFECTS[i][4], DEFECTS[i][5]
		local text = source(file)
		local first = text:find(old, 1, true)

		t.ok(first and not text:find(old, first + 1, true), name .. ": the defect's text is in " .. file .. " once")

		if first then
			local planted = text:sub(1, first - 1) .. new .. text:sub(first + #old)
			local original = numbers_twin

			-- The case builds its twin from the planted source.
			numbers_twin = function(t_, options)
				options = options or {}
				options.sources = { [MOD_DIR .. file] = planted }

				return original(t_, options)
			end

			local ok = pcall(CASES[case], t, false)

			numbers_twin = original
			t.ok(not ok, name .. ": the " .. case .. " case fails")
		end
	end
end

tests[#tests + 1] = { "the number comparison fails for each planted defect of the numbered candidates", function(t)
	check_defects(t, {
		{ "demote without the push", "HealthbarsRecords.lua",
			"\tif e.n_num > 0 then\n\t\tpush_numc(st, e)\n", "\tif false then\n\t\tpush_numc(st, e)\n", "demotion" },
		{ "candidates' numbers that stand still", "HealthbarsDraw.lua",
			"\tif text and n_numc then\n", "\tif false then\n", "demotion" },
		{ "candidates' numbers counted down twice a frame", "HealthbarsDraw.lua",
			"\t\t\tnumbers(numc[i], dt)\n", "\t\t\tnumbers(numc[i], dt)\n\t\t\tnumbers(numc[i], dt)\n", "demotion" },
		{ "promote without the removal", "HealthbarsRecords.lua",
			"\tif e.ni > 0 then\n\t\tremove_numc(st, e)\n\tend\n\n\tif e.trev ~= st.cfg.rev then",
			"\tif e.trev ~= st.cfg.rev then", "demotion" },
		{ "no numc part in the revision pass", "HealthbarsRecords.lua",
			"\tfor i = 1, st.n_numc do\n\t\tlocal e = numc[i]\n\n\t\tif not numbers_on(st, e)",
			"\tfor i = 1, 0 do\n\t\tlocal e = numc[i]\n\n\t\tif not numbers_on(st, e)", "off_on_member" },
		{ "NUM.clear resetting num_next", "HealthbarsNumbers.lua",
			"\te.num_head = false\n\te.n_num = 0\nend\n", "\te.num_head = false\n\te.n_num = 0\n\te.num_next = false\nend\n",
			"off_on_member" },
		{ "NUM.drop resetting num_next", "HealthbarsNumbers.lua",
			"\te.n_num = e.n_num - 1\n", "\te.n_num = e.n_num - 1\n\te.num_next = false\n", "expiry_under_crit" },
	})
end }

tests[#tests + 1] = { "the number comparison fails for each planted defect of the countdown out of view", function(t)
	check_defects(t, {
		{ "records' numbers that stand still out of view", "HealthbarsDraw.lua",
			"\t\tif n_num > 0 and not (A > 0) then\n", "\t\tif n_num > 0 and in_view and not (A > 0) then\n", "out_of_view" },
		{ "drawn numbers counted down twice a frame", "HealthbarsDraw.lua",
			"\t\tif n_num > 0 and not (A > 0) then\n", "\t\tif n_num > 0 then\n", "out_of_view" },
		{ "numbers that count down only while the record is visible", "HealthbarsDraw.lua",
			"\t\tif n_num > 0 and not (A > 0) then\n", "\t\tif n_num > 0 and e.vis > 0 and not (A > 0) then\n", "demotion" },
		{ "a dead enemy's numbers that stand still while they are not drawn", "HealthbarsDraw.lua",
			"\t\tif n_num > 0 and not (A > 0) then\n", "\t\tif n_num > 0 and not e.dying and not (A > 0) then\n",
			"corpse_out_of_view" },
		{ "an expand that waits for the number to be drawn", "HealthbarsDraw.lua",
			"\t\t\t\tnode.etime = etime + dt\n\t\t\tend\n\t\tend\n\n\t\tif time >= 3 then\n\t\t\tf_num_drop(f_pool, e, prev, node)\n",
			"\t\t\tend\n\t\tend\n\n\t\tif time >= 3 then\n\t\t\tf_num_drop(f_pool, e, prev, node)\n", "pop_in" },
		{ "a number that stays when its time ran out unseen", "HealthbarsDraw.lua",
			"\t\tif time >= 3 then\n\t\t\tf_num_drop(f_pool, e, prev, node)\n",
			"\t\tif false then\n\t\t\tf_num_drop(f_pool, e, prev, node)\n", "out_of_view" },
	})
end }

tests[#tests + 1] = { "the text comparison fails for each planted defect of the DPS report", function(t)
	check_defects(t, {
		{ "no 1 s rule", "HealthbarsRecords.lua",
			"format_dps(elapsed > 1 and dealt / elapsed or dealt)", "format_dps(dealt / elapsed)", "dps" },
		{ "no baseline", "HealthbarsRecords.lua",
			"math_max(e.damage - e.damage0, 0)", "math_max(e.damage, 0)", "dps" },
		{ "the clock from the death frame's previous frame", "HealthbarsRecords.lua",
			"dps_text_of(st.format_dps, t - e.damage_started_t,", "dps_text_of(st.format_dps, t - dt - e.damage_started_t,",
			"dps" },
		{ "drawn in the frame its timer reaches 0", "HealthbarsRecords.lua",
			"\t\tif dps <= 0 then\n\t\t\te.dps_text = false\n\t\tend\n", "", "dps" },
		{ "drawn at the numbers' height", "HealthbarsDraw.lua",
			"local y = y0 + slot[7]\n", "local y = y0\n", "dps" },
		{ "a candidate killed for its report alone released", "HealthbarsRecords.lua",
			"return st.draws_dps and cfg.dps_dur > 0", "return false and cfg.dps_dur > 0", "member_dps_kill" },
		{ "candidates of a breed turned off kept until the sweep", "HealthbarsRecords.lua",
			"\t\tif e.features.enabled ~= true then\n\t\t\trelease(st, e)\n\t\telse\n\t\t\tgrid_flags(st, e)",
			"\t\tif false then\n\t\t\trelease(st, e)\n\t\telse\n\t\t\tgrid_flags(st, e)", "breed_toggle" },
	})
end }

tests[#tests + 1] = { "the text comparison fails for each planted defect of the info label", function(t)
	check_defects(t, {
		{ "drawn at the numbers' height", "HealthbarsDraw.lua",
			"local y = y0 - slot[7]\n", "local y = y0\n", "labels" },
		{ "a record with only its label not drawn", "HealthbarsDraw.lua",
			"(e.bar_on or n_num > 0 or text and (e.dps_text or e.label) or grid and e.g_n > 0)",
			"(e.bar_on or n_num > 0 or text and e.dps_text or grid and e.g_n > 0)", "labels" },
		{ "no zone read at a report", "HealthbarsRecords.lua",
			"\telseif e.label_zoned and e.trev == st.cfg.rev then\n\t\tread_zone(st, e, live_ext(st, e))",
			"\telseif false then\n\t\tread_zone(st, e, live_ext(st, e))", "labels" },
		{ "the zone read at reports for records only", "HealthbarsRecords.lua",
			"\telseif e.label_zoned and e.trev == st.cfg.rev then",
			"\telseif e.label_zoned and e.trev == st.cfg.rev and e.state == REC then", "zone_shield" },
		{ "no zone read at a refresh", "HealthbarsRecords.lua",
			"\t\tif zoned then\n\t\t\tread_zone(st, e, live_ext(st, e))\n\t\tend\n", "", "zone_untracked" },
		{ "the revision pass skips dying records", "HealthbarsRecords.lua",
			"\t\tlocal e = recs[i]\n\n\t\trefresh_text(st, e)\n",
			"\t\tlocal e = recs[i]\n\n\t\tif not e.dying then\n\t\t\trefresh_text(st, e)\n\t\tend\n",
			"post_kill_settings" },
		{ "no zone read at a health change without a number", "HealthbarsRecords.lua",
			"\telseif e.label_zoned then\n\t\tlocal ext = e.ext", "\telseif false then\n\t\tlocal ext = e.ext", "labels" },
		{ "a zone change that leaves the label", "HealthbarsRecords.lua",
			"\t\tif e.label_zoned then\n\t\t\te.label = armour_label(st, e)", "\t\tif false then\n\t\t\te.label = armour_label(st, e)",
			"labels" },
		{ "the post-kill hide keeps the label", "HealthbarsRecords.lua",
			"\te.nums_on = false\n\te.label = false\n", "\te.nums_on = false\n", "labels" },
		{ "full debug keeps the name mode", "HealthbarsRecords.lua",
			"if not full_debug and e.features.info_label_content == st.label_name_mode then",
			"if e.features.info_label_content == st.label_name_mode then", "labels" },
		{ "no refresh at a promotion", "HealthbarsRecords.lua",
			"\tif e.trev ~= st.cfg.rev then\n\t\trefresh_text(st, e)", "\tif false then\n\t\trefresh_text(st, e)", "labels" },
	})
end }

-- ---------------------------------------------------------------------------
-- The healthbars' width (#191): healthbar_width_scale against the frozen marker built that wide
-- ---------------------------------------------------------------------------

-- A twin whose marker has bars `percent` of 120 wide, with every text and both indicators' categories on.
-- Path R has the setting from the start, or with `later` only from Twin:widen on: until then nothing is
-- compared, as the marker is that wide already. options.own: the width is the enemy's own (the feature
-- width_percent), and all others' stands at 130 %.
local function width_twin(t, client, sources, percent, later, options)
	options = options or {}
	status_support(t)

	local settings = { bleed = true, skullcrusher = true, show_armour_type = true, show_damage_numbers = true,
		show_dps = true, dps_report_duration = 3, post_kill_display_duration = 4,
		healthbar_width_scale = options.own and 130 or not later and percent or nil }

	for k, v in pairs(options.settings or {}) do
		settings[k] = v
	end

	return status_twin(t, { settings = settings,
		features = { show_info_label = true, show_damage_numbers = true, show_dps = true,
			width_percent = options.own and not later and percent or false },
		fake = { expire = false }, shield = options.shield, bar_width = 120 * percent / 100, apart = later }, client,
		sources)
end

-- The width comes to Path R, for every enemy or as this one's `own`; from this frame on both sides are
-- compared.
function Twin:widen(percent, own)
	if own then
		self:set_feature("width_percent", percent)
	else
		self:set("healthbar_width_scale", percent)
	end

	self.apart = false
end

-- What the enemy is doing when the width changes: each runs up to that moment, calls change(), and
-- goes on until what the change could have left behind would show.
local WIDTH = {}

-- A bar whose animation ended: nothing computes its geometry again until its health changes.
WIDTH.settled = function(t, twin, change)
	twin:run(0.2)
	twin:hit(600)
	twin:run(1.5)
	t.eq(twin:entry().settled, true, "the bar is settled")
	t.ok(twin:entry().w_b > 0 and twin:entry().w_g == 0)
	change()
	twin:run(1)
	twin:hit(200)
	twin:run(0.5)
end

WIDTH.ghost = function(t, twin, change)
	twin:run(0.2)
	twin:hit(700)
	twin:run(0.03)
	t.ok(twin:entry().w_g > 0, "the ghost trails")
	change()
	twin:run(1)
	t.ok(twin.drawn.ghost_bar > 0, "compared while it trailed")
end

-- A small hit during the ghost's animation leaves a sliver of it, which stays once the bar is settled.
WIDTH.sliver = function(t, twin, change)
	twin:run(0.2)
	twin:hit(120)
	twin:run(0.1)
	twin:hit(300)
	twin:run(0.02)
	twin:hit(30)
	twin:run(1)
	t.ok(twin:entry().settled and twin:entry().w_g > 0, "settled with a sliver of the ghost")
	change()
	twin:run(0.5)
	t.ok(twin.drawn.ghost_bar > 0, "compared with it")
end

WIDTH.fade_out = function(t, twin, change)
	twin:run(0.2)
	twin:hit(500)
	twin:run_until(function()
		return twin:entry().fade >= 0
	end, 6)
	change()
	twin:run(1)
	t.ok(twin.drawn.bar > 0, "compared while it faded")
end

-- A dead enemy's bar, its fill empty, in its post-kill display with its DPS report.
WIDTH.dead = function(t, twin, change)
	twin:run(0.2)
	twin:hit(500)
	twin:run(1)
	twin:kill()
	twin:run(1.5)
	t.ok(twin:entry().dying and twin:entry().settled and twin:entry().bar_on, "a dead, settled bar")
	change()
	twin:run_to_removal(10)
	t.ok(twin.drawn.background > 0 and twin.numbers.dps > 0, "compared with its background and DPS report")
end

-- A bar that went quiet: its enemy is a candidate again and keeps the bar's last geometry. A debuff brings
-- it back without a change of its health.
WIDTH.quiet = function(t, twin, change)
	twin:run(0.2)
	twin:hit(450)
	twin:run(0.2)
	twin:run_until(function()
		return twin:entry().state == twin.Records.CAND
	end, 9)
	t.ok(twin:entry().logic, "with its bar logic")
	change()
	twin:run(0.3)
	t.eq(twin:entry().state, twin.Records.CAND, "the width is no reason to show it")
	twin.fake:add(VIS_DEBUFF, twin.d.t, 2)
	twin:run(1)
	t.eq(twin:entry().state, twin.Records.REC)
	t.ok(twin.drawn.background > 0, "compared with its background")
end

-- Indicators in both rows, the info label and damage numbers, with a shield; the slots are written
-- in the change's own frame, not by a later poll.
WIDTH.everything = function(t, twin, change)
	twin.fake:add(VIS_DEBUFF, 0, 2)
	twin.fake:add("bleed", 0, 3)
	twin:run(0.3)
	twin:shield(60)
	twin:hit(300)
	twin:run(0.4)
	twin:hit(120)
	twin:run(0.1)

	local e = twin:entry()
	local before, polls = e.grid.slots[1].x, e.status.polls

	t.eq(e.g_n, 2)
	change()
	twin:frame()

	if e.W ~= 120 then
		t.ok(e.grid.slots[1].x ~= before, "the slots moved in the change's frame")
	end

	t.ok(e.status.polls - polls <= 1)
	twin:run(1)
	t.ok(twin.drawn.shield_bar > 0 and twin.numbers.labels > 0 and twin.numbers.drawn > 0 and twin.status.slots > 0,
		"compared with all of them")
end

local WIDTH_SHIELD = { everything = { 100, 100 } }

local function width_case(t, name, client, percent, sources, own)
	local twin = width_twin(t, client, sources, percent, true, { shield = WIDTH_SHIELD[name], own = own })
	local changed = false

	WIDTH[name](t, twin, function()
		changed = true
		twin:widen(percent, own)
	end)
	t.ok(changed and not twin.apart)

	return twin
end

tests[#tests + 1] = { "at every width the bars, texts and indicators are the marker's built that wide", function(t)
	t.need_game_source()

	-- The scripted fight, a host's (a client sees its heal, which comes without a report, a little later than
	-- the marker). 83: a typed value, between the slider's steps.
	for _, percent in ipairs({ 50, 75, 83, 125, 150 }) do
		for _, shielded in ipairs({ false, true }) do
			local ok, err = pcall(function()
				local twin = numbers_twin(t, { seed = 300 + percent, shield = shielded and { 100, 100 } or nil,
					settings = { show_dps = true, dps_report_duration = 3, healthbar_width_scale = percent },
					bar_width = 120 * percent / 100 })

				main_fight(twin, shielded)

				for _, id in ipairs({ "bar", "ghost_bar", "background", "bar_end" }) do
					t.ok(twin.drawn[id] > 0, id .. " was compared while drawn")
				end

				t.ok(twin.numbers.drawn > 0 and twin.numbers.dps > 0 and twin.numbers.labels > 0, "texts were compared")
			end)

			if not ok then
				t.fail(percent .. " %" .. (shielded and ", shield" or "") .. ": " .. tostring(err))
			end
		end
	end
end }

tests[#tests + 1] = { "a width that changes in a fight leaves nothing of the old one, whatever the enemy is doing", function(t)
	t.need_game_source()

	for _, name in ipairs({ "settled", "ghost", "sliver", "fade_out", "dead", "quiet", "everything" }) do
		for _, percent in ipairs({ 50, 83, 150 }) do
			for _, client in ipairs({ false, true }) do
				local ok, err = pcall(width_case, t, name, client, percent)

				if not ok then
					t.fail(name .. ", " .. percent .. " %" .. (client and ", client" or ", host") .. ": " .. tostring(err))
				end
			end
		end
	end
end }

tests[#tests + 1] = { "an enemy's own width: the marker's built that wide, from the start and after a change in a fight, beside another width for the rest", function(t)
	t.need_game_source()

	for _, percent in ipairs({ 50, 83, 150 }) do
		for _, client in ipairs({ false, true }) do
			local where = percent .. " %" .. (client and ", client" or ", host")
			local ok, err = pcall(function()
				local twin = width_twin(t, client, nil, percent, false, { shield = { 100, 100 }, own = true })

				twin.fake:add(VIS_DEBUFF, 0, 2)
				twin.fake:add("bleed", 0, 3)
				twin:run(0.3)
				twin:shield(60)
				twin:hit(400)
				twin:run(1)
				twin:kill()
				twin:run_to_removal(10)
				t.ok(twin.drawn.bar > 0 and twin.drawn.background > 0 and twin.numbers.labels > 0 and twin.status.slots > 0)
				t.eq(twin.st.span.W, 156, "the others' width")
			end)

			if not ok then
				t.fail("from the start, " .. where .. ": " .. tostring(err))
			end

			for _, name in ipairs({ "settled", "ghost", "sliver", "fade_out", "dead", "quiet", "everything" }) do
				ok, err = pcall(width_case, t, name, client, percent, nil, true)

				if not ok then
					t.fail(name .. ", " .. where .. ": " .. tostring(err))
				end
			end
		end
	end

	-- Off again: the width of the rest, on a settled bar.
	local twin = width_twin(t, false, nil, 130, false, {})

	twin:set_feature("width_percent", 50)
	twin.apart = true
	twin:run(0.2)
	twin:hit(600)
	twin:run(1.5)
	t.eq(twin:entry().W, 60)
	twin:widen(false, true)
	twin:run(0.5)
	t.ok(twin.drawn.background > 0)
end }

tests[#tests + 1] = { "back at 100 % everything is as without the setting; without bars the width counts as 100 %", function(t)
	for _, client in ipairs({ false, true }) do
		-- 100, 150, 50 and back in a fight.
		local twin = width_twin(t, client, nil, 100, false, { shield = { 100, 100 } })

		twin.fake:add(VIS_DEBUFF, 0, 2)
		twin:run(0.3)
		twin:hit(500)
		twin:run(1)
		twin.apart = true

		for _, percent in ipairs({ 150, 50 }) do
			twin:set("healthbar_width_scale", percent)
			twin:frame()
			t.eq(twin:entry().W, 120 * percent / 100)
		end

		twin:widen(100)
		twin:run(0.5)
		twin:hit(100)
		twin:run(0.5)
		twin:kill()
		twin:run_to_removal(10)

		-- The bars off for all enemies: the numbers, the label and the indicators stay at 100 %'s places.
		twin = width_twin(t, client, nil, 100, false, { settings = { show_bar = false, healthbar_width_scale = 50 } })
		twin.fake:add(VIS_DEBUFF, 0, 2)
		twin.fake:add("bleed", 0, 3)
		twin:run(0.3)
		twin:hit(500)
		twin:run(1)
		twin:kill()
		twin:run_to_removal(10)
		t.eq(twin.st.span.W, 120)
		t.ok(twin.drawn.bar == 0 and twin.numbers.drawn > 0 and twin.numbers.labels > 0 and twin.status.slots > 0)
	end
end }

-- Planted defects: each { name, file, text, planted text, case, own } must make its case fail on the host,
-- with `own` as the enemy's own width.
tests[#tests + 1] = { "the width comparison fails for each planted defect", function(t)
	t.need_game_source()

	for i, defect in ipairs({
		{ "no geometry of old entries", "HealthbarsRecords.lua", "\tif e.logic then\n\t\tlayout(st, e, e.fh, e.fg)\n",
			"\tif false then\n\t\tlayout(st, e, e.fh, e.fg)\n", "settled" },
		{ "none of a dead bar", "HealthbarsRecords.lua", "\tif e.logic then\n\t\tlayout(st, e, e.fh, e.fg)\n",
			"\tif e.logic and not e.dying then\n\t\tlayout(st, e, e.fh, e.fg)\n", "dead" },
		{ "none of the candidates", "HealthbarsRecords.lua", "\t\t\tgrid_flags(st, e)\n\t\t\tfit_width(st, e)\n",
			"\t\t\tgrid_flags(st, e)\n", "quiet" },
		{ "none of the records", "HealthbarsRecords.lua", "\t\tgrid_flags(st, e)\n\t\tfit_width(st, e)\n",
			"\t\tgrid_flags(st, e)\n", "settled" },
		{ "the fractions swapped", "HealthbarsRecords.lua", "\t\tlayout(st, e, e.fh, e.fg)\n\tend\n",
			"\t\tlayout(st, e, e.fg, e.fh)\n\tend\n", "sliver" },
		{ "the old left end", "HealthbarsRecords.lua", "\te.fill_x = -W * 0.5\n", "\te.fill_x = e.fill_x == 0 and -W * 0.5 or e.fill_x\n",
			"settled" },
		{ "the end cap at the released bar's middle", "HealthbarsRecords.lua", "st.half_cap - left\n", "st.half_cap + 60\n",
			"settled" },
		{ "the slots on the released bar's grid", "HealthbarsRecords.lua", "Layout.overhead_grid(e.W, st.bar_height)",
			"Layout.overhead_grid(st.base_w, st.bar_height)", "everything" },
		{ "the shield line of the released bar", "HealthbarsRecords.lua", "shield_frac > 0 and e.W * math_clamp",
			"shield_frac > 0 and st.base_w * math_clamp", "everything" },
		{ "the gap scaled too", "HealthbarsRecords.lua", "\te.fill_x = -W * 0.5\n",
			"\te.fill_x = -W * 0.5\n\tst.spacing = 2 * W / 120\n", "settled" },
		{ "the end cap scaled too", "HealthbarsRecords.lua", "\te.fill_x = -W * 0.5\n",
			"\te.fill_x = -W * 0.5\n\tst.half_cap = 6 * W / 120\n", "settled" },
		{ "the texts at the released bar's left end", "HealthbarsDraw.lua", "\tlocal x0 = (xb + e.fill_x) + 1\n",
			"\tlocal x0 = (xb + -60) + 1\n", "everything" },
		{ "no width for an enemy on screen", "HealthbarsRecords.lua", "\tif W == e.W then\n",
			"\tif W == e.W or e.state == REC then\n", "settled" },
		{ "an own width ignored", "HealthbarsRecords.lua", "(cfg.show_bar and e.features.width_percent or cfg.width_percent)",
			"cfg.width_percent", "settled", true },
		{ "an own width of the rest's", "HealthbarsRecords.lua", "(cfg.show_bar and e.features.width_percent or cfg.width_percent) / 100",
			"(cfg.show_bar and e.features.width_percent or 100) * cfg.width_percent / 10000", "settled", true },
	}) do
		local name, file, old, new, case = defect[1], defect[2], defect[3], defect[4], defect[5]
		local handle = assert(io.open(t.root .. MOD_DIR .. file, "rb"))
		local text = handle:read("*a"):gsub("\r\n", "\n")

		handle:close()

		local first = text:find(old, 1, true)

		t.ok(first and not text:find(old, first + 1, true), name .. ": the defect's text is once in " .. file)

		if first then
			local planted = text:sub(1, first - 1) .. new .. text:sub(first + #old)

			t.ok(loadstring(planted), name .. ": the planted file compiles")
			t.ok(not pcall(width_case, t, case, false, 50, { [MOD_DIR .. file] = planted }, defect[6]), name .. ": the " .. case ..
				" case fails")
		end
	end
end }

return tests
