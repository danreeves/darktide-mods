-- The twin driver: one scripted fight runs through the real world-marker template
-- (support/marker_driver.lua: on_enter and update_function on a widget built from the template's
-- own definition) and through HealthbarsRecords.lua, with the game's own HudHealthBarLogic on both
-- sides. Every frame it compares what the marker would draw with what the record says: alpha, the
-- visibility, fade, post-kill, DPS and removal timers, the damage and line of sight, and for every
-- bar pass (fill, ghost, background, end cap, shield) whether it is drawn and where.
--
-- Both sides get the same health, shield, line of sight, deaths and frame times (dt between
-- 1/144 and 1/30 s, seeded). Hits come with attack reports through a ring like
-- AttackReportManager's; heals come without one. The host reads records every frame, as the
-- marker does. Line of sight uses the "fade" policy (a pending ray counts as clear), which is the
-- markers' behaviour for a marker whose first ray just went out; ray results reach both sides only
-- while the record could show (window open, bar on), as HealthbarsSight only casts for those.
--
-- Numbers are compared bit for bit. The differences by design are tested apart: a candidate killed
-- with nothing to show is released, where the marker still shows the dead bar for two frames; and
-- one killed with only a DPS report to show (which R1 does not draw) is released too, while the
-- marker draws none of the bar's passes either.

local MOD_DIR = "Healthbars/scripts/mods/Healthbars/"
local HEALTH_BAR_LOGIC = "scripts/ui/hud/elements/hud_health_bar_logic"
local RING_SIZE = 2048

local Twin = {}
Twin.__index = Twin

-- options: settings, features, full_debug, shield = { health, max }, seed
local function new_twin(t, options)
	t.need_game_source()

	local Driver = dofile(t.root .. "tests/Healthbars/support/marker_driver.lua")
	local d = Driver.new(t, {
		settings = options.settings,
		features = options.features,
		shield = options.shield,
		max_health = 1500,
		game_modules = { HEALTH_BAR_LOGIC },
	})
	local env, G = d.env, d.G

	-- The Psykhanium's full debug display also polls the status icons, which need a buff
	-- extension; this enemy carries no buff, so R1 (no status icons) and the marker agree.
	if options.full_debug then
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
	local cfg, dev = {}, {}

	Records.read_settings(cfg, env.mod)

	local st = Records.new({
		HudHealthBarLogic = G.require(HEALTH_BAR_LOGIC),
		template = d.template,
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
		Numbers = env:load(MOD_DIR .. "HealthbarsNumbers.lua"),
	})

	local ring = {}

	for i = 1, RING_SIZE do
		ring[i] = {}
	end

	local twin = setmetatable({
		t_ = t,
		d = d,
		G = G,
		Records = Records,
		st = st,
		ring = ring,
		manager = { _ring_buffer = ring, _write_index = 1 },
		parent = {
			player_unit = function()
				return "player"
			end,
		},
		rng = options.seed or 1,
		frame_count = 0,
		removed_frame = nil,
		promotions = 0,
		was_record = false,
		hm_visible_frames = 0,
		-- Frames in which each pass was drawn, so a test can show the comparison covered it.
		drawn = { bar = 0, ghost_bar = 0, background = 0, shield_bar = 0, bar_end = 0, hidden_after_kill = 0 },
	}, Twin)

	Records.bind(st, true, G.Managers.state.game_session, G.Managers.state.unit_spawner, twin.manager)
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

function Twin:report()
	local manager = self.manager
	local index = manager._write_index
	local entry = self.ring[index]

	entry.attacked_unit = self.d.unit
	entry.attacking_unit = "teammate"
	entry.attack_type = "melee"
	entry.hit_weakspot = false
	entry.is_critical_strike = false
	manager._write_index = index % RING_SIZE + 1
end

function Twin:hit(amount)
	self.d:damage(amount)
	self:report()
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
		t.eq(style.bar.offset[1], -60, where .. ": fill offset")
	end
end

function Twin:frame()
	local d = self.d
	local dt = self:next_dt()
	local t = d.t + dt
	local Records = self.Records

	Records.poll_ring(self.st, self.manager, t, self.parent)
	Records.update(self.st, dt, t)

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
	self.frame_count = self.frame_count + 1
	self:compare()

	if d.marker.remove and not self.removed_frame then
		self.removed_frame = self.frame_count
	end
end

function Twin:run(seconds)
	local stop = self.d.t + seconds

	while self.d.t < stop do
		self:frame()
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
	twin:hit(450) -- 30 %: the ghost trails over 0.06 s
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

	-- A hit during the fade-out: the bar keeps fading, then pops back to full.
	twin:run_until(function()
		return d.content.fade_delay ~= nil
	end, 6)
	twin:run(0.15)
	twin:hit(75)

	-- Window and fade run out, then the record waits a second and goes back to the candidates.
	twin:run_until(function()
		return d.content.visibility_delay == nil and d.content.fade_delay == nil
	end, 7)
	twin:run(1.3)
	twin.t_.eq(twin:entry().state, twin.Records.CAND, "a quiet record is a candidate again")
	twin.t_.eq(twin.promotions, 1)

	-- Back as a record: a small hit (no ghost animation), a big one, and a small one during the
	-- ghost's animation (the ghost keeps its old target and leaves a sliver).
	twin:hit(120)
	twin:run(0.1)
	twin:hit(300)
	twin:run(0.02)
	twin:hit(30)
	twin:run(1)

	twin:kill()
	twin:run_to_removal(15)
end

local function matrix_case(t, index, post_kill, show_dps, dps_duration, show_bar, show_healthbar, full_debug)
	local shielded = index % 2 == 1
	local twin = new_twin(t, {
		seed = 1000 + index,
		settings = {
			post_kill_display_duration = post_kill,
			show_dps = show_dps,
			dps_report_duration = dps_duration,
			show_bar = show_bar,
		},
		features = { show_healthbar = show_healthbar, show_dps = true },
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

tests[#tests + 1] = { "a candidate killed with only a DPS report to show is released; the marker draws no bar either", function(t)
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

	-- The one-shot kill: R1 draws no DPS report, so the record side releases at once.
	twin.Records.on_unit_died(twin.st, d.unit, d.t)
	d:kill()

	local dt = twin:next_dt()

	twin.Records.update(twin.st, dt, d.t + dt)
	t.eq(twin:entry(), nil, "released at once")

	-- The marker keeps the dead enemy for its report's 3 s, and draws none of the bar's passes.
	local frames = 0
	local style = d.widget.style

	while not d.marker.remove do
		d:update(dt)
		frames = frames + 1

		for _, id in ipairs({ "bar", "ghost_bar", "background", "shield_bar", "health_max", "bar_end" }) do
			local s = style[id]
			local drawn = d.widget.visible and d.widget.alpha_multiplier > 0 and s.visible and s.size[1] > 0

			t.ok(not drawn, "frame " .. frames .. ": the marker draws its " .. id)
		end

		dt = twin:next_dt()
		t.ok(frames < 1000, "the marker is removed")
	end

	t.ok(frames > 3 * 30, "the marker kept its report for " .. frames .. " frames")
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

return tests
