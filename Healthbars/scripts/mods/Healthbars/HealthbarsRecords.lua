-- The enemies that Path R's healthbar HUD element tracks. Each one has a pooled entry, which is a
-- candidate (tracked, nothing to show) or a record (a bar that may be visible). A candidate becomes
-- a record when its health or shield changes, or a poll of its DoT and debuff indicators finds one
-- or a change, and goes back after a second with nothing to show.
--
-- The rules a record follows are a port of the world-marker template's update function
-- (HM's template.update_function, HM below): when health is read, the 5 s visibility window
-- and its 0.35 s fade, the line-of-sight fade, the death and post-kill timers and the removal. Each
-- record's bar runs the game's own HudHealthBarLogic, and the bar geometry uses the marker's
-- expressions in the marker's order, so both give the same floats.
--
-- Health is read only where something can change:
-- - a candidate's first read takes its damage so far as the baseline: at once for a unit found by
--   the attach scan or the resync, at the next update for one from the health extension's init
--   hook (Records.spawn);
-- - a candidate is read when an attack report or a death names it (the watch list), and by a
--   sweep that reads every candidate at least every 0.2 s plus a frame (lane B), for changes that
--   come without a report;
-- - a record is read every frame on the host, where a read is a Lua field. On a client, where every
--   read is a game-session field, it is read every 0.1 s (lane A) and in a short window after each
--   attack report.
--
-- A record makes damage numbers by the marker's rules (HealthbarsNumbers.lua), coloured from the
-- health extension's last hit where it has one (the host) and otherwise from the attack reports
-- (a client). A record that goes back to the candidates keeps its numbers as a numbered candidate
-- (the numc list), as a transparent marker keeps its list [src HM:1696-1706]; they carry on when
-- it becomes a record again. A dying record makes its DPS report's text once (death_step). A record
-- with the info label keeps its text (refresh_text), localized once per HUD, and on the host the
-- hit zone it follows (read_zone).
--
-- The DoT and debuff indicators (R3): an entry whose marker would have a status state has one, made
-- in the markers' order with their poll phases; its poll timer runs while the marker's would, in a
-- lane of such states, and a due tick polls the buffs through HealthbarsCore.lua's status engine
-- and writes the entry's slot cache as the marker's writer writes its widget (status_step). As on the
-- marker, a poll whose indicators changed opens the visibility window, and an active indicator keeps
-- the record visible and from going back to the candidates (poll_due, records_pass).
--
-- Nothing here requires a file or reads an engine global at load. Records.new gets the game's
-- functions through `deps`, and ALIVE and HEALTH_ALIVE are read on every call, because the game
-- creates a new ALIVE table for each game session [src position_lookup_manager.lua:40, 44].
-- Labels in comments: [src F:n] confirmed in the source, [inferred] follows from the cited code
-- but was not observed, [hypothesis] still to be checked in the game. HM = 998ccc2's
-- HealthbarMarker.lua, frozen as tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua.

local Records = {}

local math_ceil = math.ceil
local math_clamp = math.clamp
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local pairs = pairs
local rawget = rawget
local string_find = string.find
local string_format = string.format
local type = type

-- Entry states.
local FREE = 0
local CAND = 1
local REC = 2

Records.FREE = FREE
Records.CAND = CAND
Records.REC = REC

-- Pool size kept after a detach; it grows only while more enemies are tracked at once. The same
-- for the damage numbers' pool.
local POOL_KEEP = 64
local NUMBER_POOL_KEEP = 64
-- Work cap per frame.
local WATCH_PER_FRAME = 32
-- AttackReportManager's ring [src attack_report_manager.lua:23]. More new entries than the cap in
-- one frame (a long hidden HUD, a burst) are skipped, and the sweep runs at double rate instead.
local RING_SIZE = 2048
local RING_MAX_PER_FRAME = 256
-- Lane B reads the candidates in the order they were last read, at a rate of all of them per
-- SWEEP_PERIOD (frame times above SWEEP_MAX_DT count as SWEEP_MAX_DT, so at most a sixth of them per
-- frame, twice that while boosted or without the ring), and also every candidate whose last read
-- is SWEEP_PERIOD old. So no candidate goes unread for longer than SWEEP_PERIOD plus one frame:
-- 0.233 s at 30 fps. In all it reads at most the rate's count or SWEEP_CAP a frame, whichever is
-- more: after the HUD was hidden (a menu, the tactical overlay, a hitch) every candidate is overdue
-- at once, and they are read over the next frames instead of in one. In steady play the overdue
-- reads are the rate's rounding, a few a frame, so the cap holds the bound above.
local SWEEP_PERIOD = 0.2
local SWEEP_MAX_DT = 1 / 30
local SWEEP_CAP = 32
-- Lane A on clients: a record is read every PROBE_INTERVAL. An attack report on it reads it every
-- frame for CLIENT_READ_WINDOW, shortened to CLIENT_READ_AFTER_CHANGE once the change is seen.
-- [hypothesis] a report reaches the client before or within 0.35 s of the health field; checked
-- in game (checkpoint B, R-04).
local PROBE_INTERVAL = 0.1
local CLIENT_READ_WINDOW = 0.35
local CLIENT_READ_AFTER_CHANGE = 0.1
-- Watch checkpoints after a report on a candidate, seconds after the report. The host applies the
-- damage before it writes the report [src attack.lua:391-396], so one read is enough there.
local HOST_WATCH = { 0 }
local CLIENT_WATCH = { 0, 0.1, 0.3 }
local DEATH_WATCH = { 0 }
-- A record with nothing to show goes back to the candidates after this long.
local HYSTERESIS = 1
-- A gap this long between two updates (the HUD was hidden) may have lapped the ring.
local GAP_BOOST = 0.5
-- Line of sight: the marker's fade speed [src HM:2681]; a ray result younger than LOS_FRESH is
-- reused when a candidate becomes a record again; a ray without a result after LOS_PENDING_TIMEOUT
-- counts as lost.
local LOS_SPEED = 10
local LOS_FRESH = 1
local LOS_PENDING_TIMEOUT = 0.5
-- The marker's defaults for unset settings [src HM:164-170, 236-246].
local DEFAULT_POST_KILL = 1
local DEFAULT_DPS_REPORT = 3
local MAX_DURATION = 10
-- The bars' width in percent of the template's: the default and the slider's range.
local DEFAULT_WIDTH = 100
local MIN_WIDTH = 50
local MAX_WIDTH = 150
-- What a healthbar behind other enemies keeps of its strength (#192), in percent: the default and the slider's
-- range.
local DEFAULT_COVER_OPACITY = 40
local MAX_COVER_OPACITY = 90
-- The texts' sizes in percent: the sliders' range.
local MIN_TEXT_SIZE = 50
local MAX_TEXT_SIZE = 200
-- The settings of the texts, by kind in HealthbarsDraw.lua's order: damage numbers of normal hits, weakspot hits and
-- critical hits, the DPS report, the info label.
local TEXT_SIZE_IDS = {
	"damage_number_normal_size", "damage_number_weakspot_size", "damage_number_critical_size", "dps_report_size",
	"info_label_size",
}
local TEXT_COLOR_IDS = {
	"damage_number_normal_color", "damage_number_weakspot_color", "damage_number_critical_color", "dps_report_color",
	"info_label_color",
}
-- Attack types that count as the local player's own hit [src attack_settings.lua:21].
local OWN_HIT_TYPES = {
	melee = true,
	ranged = true,
}

-- The engine's unit lookups, read at every entry point (see the file comment).
local alive_lookup, health_alive_lookup

local function refresh_lookups()
	alive_lookup = ALIVE
	health_alive_lookup = HEALTH_ALIVE

	return alive_lookup ~= nil and health_alive_lookup ~= nil
end

-- ---------------------------------------------------------------------------
-- Entries
-- ---------------------------------------------------------------------------

-- Writes every field except `gen`, so a reused entry has the same shape as a new one and references
-- nothing. -1 stands for the marker's nil in the timers.
local function reset_entry(e)
	e.state = FREE
	e.seq = 0
	e.unit = false
	e.ext = false
	e.features = false
	-- The unit's breed (Records.spawn): its weak spots and armour for the damage numbers and the
	-- info label.
	e.breed = false
	-- Index in cands / recs / watch / seed / numc, 0 = absent.
	e.ci = 0
	e.ri = 0
	e.wi = 0
	e.si = 0
	e.ni = 0
	-- Lane B's list of candidates.
	e.lb_prev = false
	e.lb_next = false
	-- Health: the unit's own max health, read once, and the damage at the last read, capped at it.
	-- damage0 is the damage at the first read, which the DPS report leaves out (HM's
	-- content.damage_taken_at_enter [src HM:874, 1357-1364]).
	e.seeded = false
	e.max_health = 0
	e.damage = 0
	e.damage0 = 0
	e.probe_t = 0
	e.shielded = false
	e.shield = -1
	-- The shield's maximum, once read (0 = not yet).
	e.shield_max = 0
	e.shield_frac = 0
	e.watch_offsets = HOST_WATCH
	e.watch_k = 0
	e.watch_t0 = 0
	e.watch_due = 0
	e.read_until = -1
	e.next_probe = 0
	e.died_seen = false
	-- An attack report of the local player's own melee or ranged hit, for HealthbarsSight.
	e.rep_local = false
	-- The time of the last one, and the fade behind other enemies (HealthbarsCover.lua).
	e.own_t = -1000
	e.cov = false
	e.cov_p = 0
	e.cov_run = 0
	e.cov_look = -1
	-- The bar: its HudHealthBarLogic (from the first promotion on), the health it was last given
	-- (-1 before), the last fractions it gave, its width and left end (fit_width) and HM's geometry, in
	-- UI units.
	e.logic = false
	e.logic_health = -1
	e.fh = 1
	e.fg = 1
	e.settled = true
	e.W = 0
	e.fill_x = 0
	e.w_h = 0
	e.w_g = 0
	e.off_g = 0
	e.w_b = 0
	e.off_b = 0
	e.off_cap = 0
	e.w_s = 0
	-- Visibility: window = content.visibility_delay, fade = content.fade_delay.
	e.window = -1
	e.fade = -1
	e.vis = 0
	e.alpha = 0
	e.bar_on = false
	e.damage_started = false
	e.damage_started_t = 0
	e.dying = false
	e.death_init = false
	e.remove_t = 0
	e.pk_t = -1
	e.dps_t = -1
	e.pk_visible = true
	e.remove = false
	e.quiet_t = 0
	-- Line of sight, written by HealthbarsSight; los_t = time of the last result, -1 = none.
	e.los = 0
	e.los_on = false
	e.los_blocked = false
	e.los_age = 0
	e.los_pend = false
	e.los_pend_t = 0
	e.los_t = -1
	e.los_stale = false
	-- Projection cache, written by HealthbarsDraw.
	e.node = 0
	e.in_view = false
	e.ax = 0
	e.ay = 0
	e.az = 0
	e.d2 = 0
	e.px = 0
	e.py = 0
	e.pa = 0
	e.place = 0
	e.unlisted = false
	-- A client's colours for the next damage number, from the attack reports with damage since the
	-- last health change (on_report): the last one's weak spot, the critical hits of its poll OR'd,
	-- and that poll's time (-1 = none). The host keeps none: hit_colour reads its health extension.
	e.hit_ws = false
	e.hit_crit = false
	e.hit_t = -1
	-- R2's texts. The damage numbers: whether the entry makes them, the newest (a list linked
	-- through the numbers, newest first), how many, and whether the next damage starts a new one
	-- (HM's content.add_on_next_number). The info label: its text (false = none), whether it follows
	-- the hit zone, and the zone of the last hit (false = HM's default). trev is the settings
	-- revision the flags were taken at; dps_text the DPS report's text while it shows (death_step).
	e.nums_on = false
	e.num_head = false
	e.n_num = 0
	e.num_next = false
	e.label = false
	e.label_zoned = false
	e.zone = false
	e.trev = -1
	e.dps_text = false
	-- R3's DoT and debuff indicators. status: the entry's status state (HealthbarsStatus.lua) while it
	-- has one. spare: a state of an earlier life, and grid: the slot cache (Layout.write_overhead),
	-- both kept with the pooled entry, so a reused entry allocates neither. g_n: the cache's slots that
	-- draw something; g_act: the state shows an indicator; had: HM's marker._had_active_debuff. combo
	-- and g_row: HM's categories and label row (grid_flags). li and bi: the index in the poll lane
	-- and in the births, 0 = absent.
	e.status = false
	e.spare = e.spare or false
	e.grid = e.grid or false
	e.g_n = 0
	e.g_act = false
	e.had = false
	e.combo = 0
	e.g_row = false
	e.li = 0
	e.bi = 0
end

-- The constructor lists every field that reset_entry writes, so the table gets its shape at
-- creation.
local function new_entry(st)
	local e = {
		state = FREE, gen = 0, seq = 0, unit = false, ext = false, features = false, breed = false,
		ci = 0, ri = 0, wi = 0, si = 0, ni = 0, lb_prev = false, lb_next = false,
		seeded = false, max_health = 0, damage = 0, damage0 = 0, probe_t = 0, shielded = false, shield = -1,
		shield_max = 0, shield_frac = 0,
		watch_offsets = HOST_WATCH, watch_k = 0, watch_t0 = 0, watch_due = 0, read_until = -1, next_probe = 0,
		died_seen = false, rep_local = false, own_t = -1000, cov = false, cov_p = 0, cov_run = 0, cov_look = -1,
		logic = false, logic_health = -1, fh = 1, fg = 1, settled = true, W = 0, fill_x = 0,
		w_h = 0, w_g = 0, off_g = 0, w_b = 0, off_b = 0, off_cap = 0, w_s = 0,
		window = -1, fade = -1, vis = 0, alpha = 0, bar_on = false, damage_started = false, damage_started_t = 0,
		dying = false, death_init = false, remove_t = 0, pk_t = -1, dps_t = -1, pk_visible = true, remove = false,
		quiet_t = 0,
		los = 0, los_on = false, los_blocked = false, los_age = 0, los_pend = false, los_pend_t = 0, los_t = -1,
		los_stale = false,
		node = 0, in_view = false, ax = 0, ay = 0, az = 0, d2 = 0, px = 0, py = 0, pa = 0, place = 0, unlisted = false,
		hit_ws = false, hit_crit = false, hit_t = -1,
		nums_on = false, num_head = false, n_num = 0, num_next = false,
		label = false, label_zoned = false, zone = false, trev = -1, dps_text = false,
		status = false, spare = false, grid = false, g_n = 0, g_act = false, had = false, combo = 0, g_row = false,
		li = 0, bi = 0,
	}

	st.n_created = st.n_created + 1

	return e
end

Records.reset_entry = reset_entry

-- ---------------------------------------------------------------------------
-- Containers. cands, watch and seed are dense with swap-remove; recs is dense and sorted by seq.
-- ---------------------------------------------------------------------------

-- Candidates are in `cands` (dense, swap-remove) and in a list from the least recently read
-- (lb_head) to the most recently read (lb_tail), which lane B reads from the head.
local function lb_push(st, e)
	local tail = st.lb_tail

	e.lb_prev = tail
	e.lb_next = false

	if tail then
		tail.lb_next = e
	else
		st.lb_head = e
	end

	st.lb_tail = e
end

local function lb_unlink(st, e)
	local prev, next_e = e.lb_prev, e.lb_next

	if prev then
		prev.lb_next = next_e
	else
		st.lb_head = next_e
	end

	if next_e then
		next_e.lb_prev = prev
	else
		st.lb_tail = prev
	end

	e.lb_prev = false
	e.lb_next = false
end

-- A candidate was read: to the end of lane B's list.
local function lb_touch(st, e)
	if e.ci > 0 and st.lb_tail ~= e then
		lb_unlink(st, e)
		lb_push(st, e)
	end
end

local function push_cand(st, e)
	local n = st.n_cands + 1

	st.cands[n] = e
	st.n_cands = n
	e.ci = n
	lb_push(st, e)
end

local function remove_cand(st, e)
	local cands = st.cands
	local i = e.ci
	local n = st.n_cands

	if i ~= n then
		local moved = cands[n]

		cands[i] = moved
		moved.ci = i
	end

	cands[n] = nil
	st.n_cands = n - 1
	e.ci = 0
	lb_unlink(st, e)
end

local function remove_watch(st, e)
	local watch = st.watch
	local i = e.wi
	local n = st.n_watch

	if i ~= n then
		local moved = watch[n]

		watch[i] = moved
		moved.wi = i
	end

	watch[n] = nil
	st.n_watch = n - 1
	e.wi = 0
end

-- The seed list is a stack: the top (index n_seed) is seeded first.
local function push_seed(st, e)
	local n = st.n_seed + 1

	st.seed[n] = e
	st.n_seed = n
	e.si = n
end

local function remove_seed(st, e)
	local seed = st.seed
	local i = e.si
	local n = st.n_seed

	if i ~= n then
		local moved = seed[n]

		seed[i] = moved
		moved.si = i
	end

	seed[n] = nil
	st.n_seed = n - 1
	e.si = 0
end

-- Candidates that kept live damage numbers from their time as a record. Dense with swap-remove,
-- like the watch list; e.ni is the index, 0 = not listed.
local function push_numc(st, e)
	local n = st.n_numc + 1

	st.numc[n] = e
	st.n_numc = n
	e.ni = n
end

local function remove_numc(st, e)
	local numc = st.numc
	local i = e.ni
	local n = st.n_numc

	if i ~= n then
		local moved = numc[n]

		numc[i] = moved
		moved.ni = i
	end

	numc[n] = nil
	st.n_numc = n - 1
	e.ni = 0
end

-- Inserts a record in seq order: the order of the draw calls and of the first rays, and without the draw's
-- st.nearest also the one in which bars overlap, as markers overlap in their insertion order [src
-- hud_element_world_markers.lua:543-548]. O(records), at event rate.
local function insert_rec(st, e)
	local recs = st.recs
	local seq = e.seq
	local i = st.n_recs

	while i > 0 do
		local other = recs[i]

		if other.seq < seq then
			break
		end

		recs[i + 1] = other
		other.ri = i + 1
		i = i - 1
	end

	recs[i + 1] = e
	e.ri = i + 1
	st.n_recs = st.n_recs + 1
end

-- Removes a record and keeps the order. Inside the records pass the pass drops it instead.
local function remove_rec(st, e)
	if st.in_pass then
		e.ri = 0

		return
	end

	local recs = st.recs
	local n = st.n_recs

	for i = e.ri, n - 1 do
		local moved = recs[i + 1]

		recs[i] = moved
		moved.ri = i
	end

	recs[n] = nil
	st.n_recs = n - 1
	e.ri = 0
end

-- R3's poll lane: the entries whose state's poll timer runs, that is whose marker's gate is open
-- (lane_sync), with their states and the states' timers beside them. Dense, swap-remove. While a
-- state is in the lane its timer is lane_t's, not its `timer` field's, so a tick that is not due
-- reads one array and no entry or state: in the game a state's first read in a frame misses the
-- CPU's caches [inferred: performance report 7.19]. A timer joins with the state's field and goes
-- back into it when it leaves, where it stands still, as the marker's timer does while its gate is
-- closed: the same floats either way. Records.status_timer reads the current one.
local function lane_add(st, e)
	local n = st.n_lane + 1
	local status = e.status

	st.lane_e[n] = e
	st.lane_s[n] = status
	st.lane_t[n] = status.timer
	st.n_lane = n
	e.li = n
end

local function lane_remove(st, e)
	local lane_e, lane_s, lane_t = st.lane_e, st.lane_s, st.lane_t
	local i = e.li
	local n = st.n_lane

	e.status.timer = lane_t[i]

	if i ~= n then
		local moved = lane_e[n]

		lane_e[i] = moved
		lane_s[i] = lane_s[n]
		lane_t[i] = lane_t[n]
		moved.li = i
	end

	lane_e[n] = false
	lane_s[n] = false
	lane_t[n] = 0
	st.n_lane = n - 1
	e.li = 0
end

-- R3's births: entries whose state is made in the next status step, in seq order (born_step).
local function born_add(st, e)
	local n = st.n_born + 1

	st.born_e[n] = e
	st.born_seq[n] = e.seq
	st.born_c[n] = e.combo
	st.n_born = n
	e.bi = n
end

-- An entry released before its birth (Records.drop takes the birth out first). The marker made its
-- state at its first update, before its death branch [src HM:1386-1391, 1590], if it ran that
-- update: its unit in ALIVE, not flagged for removal, its breed on [src
-- hud_element_world_markers.lua:296-330; HM:1308-1318]. Then the birth becomes a burn, which takes
-- the phase the marker's state took (born_step); otherwise it takes none.
local function born_release(st, e)
	local i = e.bi
	local alive = alive_lookup

	st.born_e[i] = false
	st.born_c[i] = alive and alive[e.unit] and not e.remove and e.features.enabled == true and e.combo or 0
	e.bi = 0
end

-- The entries whose slot cache draws something (st.n_gdraw), and those whose marker had an active
-- indicator (st.n_had), kept with the field.
local function set_g_n(st, e, n)
	if e.g_n > 0 then
		if n == 0 then
			st.n_gdraw = st.n_gdraw - 1
		end
	elseif n > 0 then
		st.n_gdraw = st.n_gdraw + 1
	end

	e.g_n = n
end

local function set_had(st, e, had)
	if e.had ~= had then
		e.had = had
		st.n_had = st.n_had + (had and 1 or -1)
	end
end

-- Releases an entry: out of every container, generation + 1 (HealthbarsSight ignores a ray result
-- of an older generation), its damage numbers back into their pool, every reference cleared, back
-- into the pool. Its status state is made as new without a breed and kept with the slot cache for
-- its next life, the cache emptied [src HealthbarsStatus.lua:1201-1221].
local function release(st, e)
	if e.ri > 0 then
		remove_rec(st, e)
	end

	if e.ci > 0 then
		remove_cand(st, e)
	end

	if e.wi > 0 then
		remove_watch(st, e)
	end

	if e.si > 0 then
		remove_seed(st, e)
	end

	if e.ni > 0 then
		remove_numc(st, e)
	end

	if e.n_num > 0 then
		st.Numbers.clear(st.num_pool, e)
	end

	if e.li > 0 then
		lane_remove(st, e)
	end

	if e.bi > 0 then
		born_release(st, e)
	end

	set_had(st, e, false)
	set_g_n(st, e, 0)

	local grid = e.grid

	if grid then
		st.Layout.clear_overhead_cache(grid, nil)
	end

	local status = e.status

	if status then
		st.Status.reset_state(status, nil, 0)
		e.spare = status
	end

	st.by_unit[e.unit] = nil
	e.gen = e.gen + 1
	reset_entry(e)

	local n = st.n_pool + 1

	st.pool[n] = e
	st.n_pool = n
	st.n_releases = st.n_releases + 1
end

local function take_entry(st)
	local n = st.n_pool

	if n > 0 then
		local e = st.pool[n]

		st.pool[n] = nil
		st.n_pool = n - 1

		return e
	end

	return new_entry(st)
end

-- ---------------------------------------------------------------------------
-- Bar
-- ---------------------------------------------------------------------------

-- HM's bar geometry from HudHealthBarLogic's fractions, with HM's expressions in HM's order, so the
-- floats match [src HM:2632-2655]. health_max is left out: HM passes no max progress, so its width
-- is always 0 [src HM:2628; hud_health_bar_logic.lua:42, 57].
local function layout(st, e, fh, fg)
	local W, left = e.W, e.fill_x
	local w_h = W * fh
	local w_g = math_max(W * fg - w_h, 0)
	local w_b = math_max(W - w_g - w_h, 0)

	w_b = math_max(w_b - st.spacing, 0)

	e.fh = fh
	e.fg = fg
	e.w_h = w_h
	e.w_g = w_g
	e.off_g = left + w_h
	e.w_b = w_b
	e.off_b = left + W - w_b
	-- HM adds the bar's half width: minus its left end.
	e.off_cap = -(W - W * fh) + st.half_cap - left
end

-- Entry `e`'s bar width: its enemy's own (features.width_percent, Healthbars.lua's cache_breed_features)
-- while bars can show, else the General tab's. At a new one also what the old one leaves outdated: the
-- bar's geometry, which is only computed when the health animates, so it is computed again from the
-- fractions kept with it (a settled bar, a dead one in its post-kill display, a candidate that was a
-- record), and the indicators' slots, which their next write puts on the new grid (-1 is a new
-- state's revision: not written yet). The bar logic, the timers and the visibility know nothing of
-- the width, and the shield line takes it in every records pass.
local function fit_width(st, e)
	local cfg = st.cfg
	local W = st.base_w * (cfg.show_bar and e.features.width_percent or cfg.width_percent) / 100

	if W == e.W then
		return
	end

	e.W = W
	e.fill_x = -W * 0.5

	if e.logic then
		layout(st, e, e.fh, e.fg)
	end

	local status = e.status

	if status then
		status.applied_revision = -1
	end
end

-- The marker's health percentage [src HM:2307].
local function health_fraction(e)
	local max_health = e.max_health

	return max_health > 0 and math_max(0, 1 - e.damage / max_health) or 0
end

-- ---------------------------------------------------------------------------
-- Texts: the DPS report
-- ---------------------------------------------------------------------------

-- The DPS report's text as HM's logic pass makes it [src HM:592-604]: the damage dealt while the
-- marker existed (`dealt`) per second from the first damage to the death (`elapsed`), or all of it
-- when that took 1 s or less, through `format_dps`.
local function dps_text_of(format_dps, elapsed, dealt)
	return format_dps(elapsed > 1 and dealt / elapsed or dealt)
end

-- HM's format, whose %d truncates [src HM:601].
local function format_dps(dps)
	return string_format("%d DPS", dps)
end

Records.dps_text_of = dps_text_of
Records.format_dps = format_dps

-- ---------------------------------------------------------------------------
-- The health extension
-- ---------------------------------------------------------------------------

-- The entry's health extension while it is still the unit's, or nil. A removed extension is deleted,
-- after which a method call, or a read of any field it does not hold itself, raises an error
-- [src script_unit.lua:76-87; class.lua:5-11, 86-95]; a client's unit can lose it before its death
-- is read (health_gone).
-- ScriptUnit.has_extension is two table reads [src script_unit.lua:37-41, 61].
local function live_ext(st, e)
	local ext = e.ext

	if st.has_extension(e.unit, "health_system") == ext then
		return ext
	end

	return nil
end

-- ---------------------------------------------------------------------------
-- Texts: the info label
-- ---------------------------------------------------------------------------

-- The text for loc key `key`, as HM's _localize_or_fallback with the fallback "" gives it [src
-- HM:249-260], or false where that is "": no key, an empty key, or a text Localize leaves empty or
-- unlocalized. Kept per key for the HUD (the cache is emptied at Records.bind), as HM localizes an
-- enemy's name once per marker [src HM:896].
local function label_of(st, key)
	if not key or key == "" then
		return false
	end

	local cache = st.label_cache
	local text = cache[key]

	if text == nil then
		text = st.Localize(key)

		if not text or text == "" or string_find(text, "<unlocalized") then
			text = false
		end

		cache[key] = text
	end

	return text
end

-- The armour type label of entry `e` [src HM:312-323]: the breed's armour type, or its armour for
-- the zone of the last hit (the default zone without one) where the breed has armour by hit zone,
-- by the armour types' loc keys.
local function armour_label(st, e)
	local breed = e.breed
	local armor_type = breed.armor_type
	local override = breed.hitzone_armor_override

	if override then
		local zoned = override[e.zone or st.default_zone]

		if zoned then
			armor_type = zoned
		end
	end

	return label_of(st, armor_type and st.loc_keys[armor_type] or "")
end

-- The info label's text of entry `e` with the label on [src HM:305-324]: the enemy's name, or with
-- full debug or the armour type mode its armour type.
local function label_text(st, e, full_debug)
	if not full_debug and e.features.info_label_content == st.label_name_mode then
		return label_of(st, e.breed.display_name)
	end

	return armour_label(st, e)
end

Records.label_text = label_text

-- The zone of the last hit, `zone` (false: none named), as HM keeps it in last_hit_zone_name; a
-- label that follows it takes it at once.
local function set_zone(st, e, zone)
	if zone ~= e.zone then
		e.zone = zone

		if e.label_zoned then
			e.label = armour_label(st, e)
		end
	end
end

-- The zone from a live health extension (nil: none), once a hit with an owner set its last
-- damaging unit, as HM reads it in every update while it needs it [src HM:1436-1439]. Only the
-- host's hits set it [src husk_health_extension.lua:105-126]: a client's zone stays false, HM's
-- default "center_mass".
local function read_zone(st, e, ext)
	if ext and ext:last_damaging_unit() then
		set_zone(st, e, ext:last_hit_zone_name() or false)
	end
end

-- ---------------------------------------------------------------------------
-- Texts: the damage numbers' and the label's flags, the numbers' colours
-- ---------------------------------------------------------------------------

-- Whether entry `e` makes damage numbers: HM's show_damage_numbers [src HM:1326-1327], once the
-- renderer draws them (st.draws_numbers). cfg.show_numbers already holds full debug.
local function numbers_on(st, e)
	local cfg = st.cfg

	return st.draws_numbers and e.pk_visible and cfg.show_numbers and
		(cfg.full_debug or e.features.show_damage_numbers == true) or false
end

-- A record's text flags, taken again when the settings revision moved (Records.update) or at a
-- promotion, never per frame: nothing they read changes in between but at the post-kill hide,
-- which writes its own result, and the hit zone, which read_zone keeps. Numbers turned off are
-- cleared, as HM clears them at its next update [src HM:1333-1335]; nothing comes back when they
-- are turned on again. The info label: HM's show_info_label and its mode [src HM:1329-1331], once
-- the renderer draws it (st.draws_labels); a label that follows the hit zone takes the zone as it
-- is now.
local function refresh_text(st, e)
	local nums = numbers_on(st, e)

	e.nums_on = nums

	if not nums and e.n_num > 0 then
		st.Numbers.clear(st.num_pool, e)
	end

	local cfg = st.cfg
	local full_debug = cfg.full_debug

	if st.draws_labels and e.pk_visible and cfg.show_label and
		(full_debug or e.features.show_info_label == true) then
		local zoned = (full_debug or e.features.info_label_content ~= st.label_name_mode) and
			e.breed.hitzone_armor_override ~= nil

		e.label_zoned = zoned

		if zoned then
			read_zone(st, e, live_ext(st, e))
		end

		e.label = label_text(st, e, full_debug)
	else
		e.label = false
		e.label_zoned = false
	end

	e.trev = cfg.rev
end

-- The DoT and debuff indicators' flags of entry `e`, as HM's update takes them [src HM:1320-1342,
-- 1385]: combo, the categories shown on the enemy (2 for the DoTs plus 1 for the debuffs), and g_row,
-- the info label's row above the bar (use_armour_slot_offset). Both are off once the post-kill hide
-- ran (pk_visible false). cfg.show_label holds full debug, as _feature_enabled does. The row follows
-- the label's flag, not e.label, which is false for an empty or unlocalized text (label_of): the
-- marker's rows move anyway. Taken at the spawn, in the revision step and at the post-kill hide,
-- never per frame: nothing they read changes in between.
local function grid_flags(st, e)
	if e.pk_visible then
		local features, cfg = e.features, st.cfg
		local full_debug = cfg.full_debug

		e.combo = ((full_debug or features.show_dots == true) and 2 or 0) +
			((full_debug or features.show_debuffs == true) and 1 or 0)
		e.g_row = cfg.show_label and (full_debug or features.show_info_label == true) or false
	else
		e.combo = 0
		e.g_row = false
	end
end

Records.grid_flags = grid_flags

-- A damage number's weak spot and critical flags, as HM takes them [src HM:1427-1452]: from the
-- health extension once a hit with an owner set its last damaging unit (the host's; a client's is
-- never set [src husk_health_extension.lua:105-126]), the weak spot by the zone of that hit; else
-- from the attack reports since the last health change (on_report, the hook's cache in HM); else
-- white. The extension's zone is kept, for the info label (set_zone). `ext` is a live extension or
-- nil.
local function hit_colour(st, e, ext)
	if ext and ext:last_damaging_unit() then
		local zone = ext:last_hit_zone_name() or false
		local spots = e.breed.hit_zone_weakspot_types

		set_zone(st, e, zone)

		return spots and spots[zone or st.default_zone] and true or false,
			ext:was_hit_by_critical_hit_this_render_frame() == true
	elseif e.hit_t >= 0 then
		return e.hit_ws, e.hit_crit
	end

	return false, false
end

-- ---------------------------------------------------------------------------
-- Triggers, promotion, demotion
-- ---------------------------------------------------------------------------

-- A candidate becomes a record. Its bar starts settled at the health before this change: a new
-- HudHealthBarLogic skips the animation of its first update [src hud_health_bar_logic.lua:32,
-- 81-87, 214-215]. The same frame's records pass then gives it the new health, so the bar animates
-- as a marker's bar that has lived since spawn [inferred hud_health_bar_logic.lua:41-75].
--
-- The logic is created at the first promotion, at event rate, and kept until the entry is
-- released. A record that comes back continues with it, settled where it stopped, as the marker's
-- logic would be; this also keeps a ghost that stuck above the health (a small hit during the
-- ghost's animation) [src hud_health_bar_logic.lua:58-71]. Initialising it again would not reset
-- it: init() keeps _bar_progress [src hud_health_bar_logic.lua:14-33].
--
-- A numbered candidate's numbers carry on as the record's. The text flags are taken again when the
-- settings changed since, as the revision pass takes only the records', before trigger_damage adds
-- a number.
local function promote(st, e, t)
	remove_cand(st, e)

	if e.wi > 0 then
		remove_watch(st, e)
	end

	if e.ni > 0 then
		remove_numc(st, e)
	end

	if e.trev ~= st.cfg.rev then
		refresh_text(st, e)
	end

	insert_rec(st, e)
	e.state = REC
	e.quiet_t = 0
	-- Lane A's first read, spread over 0.1 s by seq.
	e.next_probe = t + PROBE_INTERVAL * (e.seq % 10 + 1) * 0.1

	if not e.logic then
		local logic = st.HudHealthBarLogic:new(st.bar_settings)
		local health = health_fraction(e)

		e.logic = logic
		logic:update(0, t, health)

		local fh, fg = logic:animated_health_fractions()

		layout(st, e, fh, fg)
		-- The update above gave fractions, so the records pass updates the logic at least once more.
		e.logic_health = health
		e.settled = false
	end

	-- Line of sight. A result younger than LOS_FRESH is kept. Without a result, "settle" hides the
	-- bar until the first one and then snaps to it; "fade" treats the pending ray as clear and fades
	-- in, as markers do [src HM:2677-2688; hud_element_world_markers.lua:824-826].
	--
	-- An older result is no better than none under "settle": a candidate gets no rays, so the enemy
	-- may have gone behind a wall, or come out, since. A marker in view keeps casting while its bar
	-- is transparent [src hud_element_world_markers.lua:345, 485-489; HM:2677-2688], so its value is
	-- current when the bar comes back; the old value would instead flash the bar through a new wall
	-- for about 0.1 s, or hide a bar now in clear view as long. So the record hides until its new
	-- result, which the stale flag asks HealthbarsSight for first. "fade" keeps the old value until
	-- then, as a marker coming back on screen does [inferred hud_element_world_markers.lua:832-859].
	local los_t = e.los_t

	if los_t >= 0 and t - los_t < LOS_FRESH then
		e.los_stale = false
	elseif st.dev.los_assume_clear then
		e.los = 1
		e.los_on = true
		e.los_blocked = false
	elseif st.los_policy == "fade" then
		if los_t >= 0 then
			e.los_stale = true
		else
			e.los_on = true
			e.los_blocked = false
		end
	else
		e.los = 0
		e.los_on = false
		e.los_blocked = false
		e.los_stale = los_t >= 0
	end

	st.n_promotions = st.n_promotions + 1
end

-- Opens the 5 s window, as HM sets content.visibility_delay [src HM:2323, 2561]. A window that
-- opens on a record whose last ray result is old asks HealthbarsSight for a new one. A record that
-- showed nothing last frame (quiet, in its hysteresis second) got no rays either, so under "settle"
-- it hides until that result, as at promotion. One that is still fading out keeps its value: it
-- was in the ray lists while it showed.
local function open_window(st, e, t)
	if e.window < 0 then
		local los_t = e.los_t

		if los_t >= 0 and t - los_t >= LOS_FRESH then
			e.los_stale = true

			if e.vis == 0 and e.los_on and st.los_policy ~= "fade" and not st.dev.los_assume_clear then
				e.los = 0
				e.los_on = false
			end
		end
	end

	e.window = st.window_duration
	e.quiet_t = 0
end

-- A health change. An increase makes a damage number of the increase, rounded up, as HM's update
-- does [src HM:1460-1505]; a kill's is the health that was left (health_gone). Without one, a label
-- that follows the hit zone reads it (the number's colours read it too). A caller with a live unit
-- has checked its extension; a dying entry's may be gone (live_ext). Every change uses up the attack
-- reports' colours, as HM clears the hook's cache [src HM:1516-1518].
local function trigger_damage(st, e, damage, t, dt)
	if e.state == CAND then
		promote(st, e, t)
	end

	open_window(st, e, t)

	local old = e.damage

	e.damage = damage

	if e.nums_on and old < damage then
		local ext = e.ext

		if e.dying then
			ext = live_ext(st, e)
		end

		local ws, crit = hit_colour(st, e, ext)

		st.Numbers.add(st.num_pool, e, math_ceil(damage - old), t, ws, crit, e.max_health)
	elseif e.label_zoned then
		local ext = e.ext

		if e.dying then
			ext = live_ext(st, e)
		end

		read_zone(st, e, ext)
	end

	e.hit_t = -1

	-- The DPS report spans first damage to death [src HM:2608-2613].
	if not e.damage_started then
		e.damage_started = true
		e.damage_started_t = t - dt
	end
end

local function trigger_shield(st, e, t)
	if e.state == CAND then
		promote(st, e, t)
	end

	open_window(st, e, t)
end

-- A record goes back to the candidates (inside the records pass, which drops it from recs). It
-- keeps its damage, shield, bar logic and geometry, head node, and line of sight with its age. One
-- with damage numbers keeps them and num_next, as a transparent marker keeps its list and
-- add_on_next_number [src HM:1490-1495, 1689-1706], and becomes a numbered candidate.
local function demote(st, e)
	e.ri = 0
	e.state = CAND
	e.vis = 0
	e.alpha = 0
	e.bar_on = false
	e.quiet_t = 0
	push_cand(st, e)
	st.n_demotions = st.n_demotions + 1

	if e.n_num > 0 then
		push_numc(st, e)
		st.n_numbered = st.n_numbered + 1
	end
end

-- ---------------------------------------------------------------------------
-- Reads
-- ---------------------------------------------------------------------------

local function entry_show_dps(st, e)
	local cfg = st.cfg

	return cfg.show_dps and (cfg.full_debug or e.features.show_dps == true)
end

-- Whether a dying candidate would draw anything as a record: for the post-kill time its bar while
-- the bar is on [src HM:2271-2272, 2700-2708], its kill number while the numbers are on and its
-- info label while the label is on (they show as long as the post-kill hide has not cleared them,
-- refresh_text [src HM:1326-1330, 372-378]), and its DoT and debuff indicators while one is enabled
-- in its categories; its DPS report for the report's time. The texts and the indicators count once
-- the renderer draws or keeps them (st.draws_numbers, draws_labels, draws_status, draws_dps).
-- Without that, a record kept for the report alone would run its bar logic, timers and fades for
-- the report's time (3 s by default) with nothing on screen, for every one-shot kill.
local function death_draws(st, e)
	local cfg = st.cfg

	if cfg.post_kill > 0 then
		local full_debug = cfg.full_debug
		local features = e.features

		if cfg.show_bar and (full_debug or features.show_healthbar == true) then
			return true
		end

		if st.draws_numbers and cfg.show_numbers and (full_debug or features.show_damage_numbers == true) then
			return true
		end

		if st.draws_labels and cfg.show_label and (full_debug or features.show_info_label == true) then
			return true
		end

		-- The DoT and debuff indicators: the marker polls the corpse and shows what it finds while
		-- its post-kill UI shows [src HM:1321-1324, 1385-1414].
		if st.draws_status then
			local combo = e.combo

			if combo > 0 and st.ANY[combo] then
				return true
			end
		end
	end

	return st.draws_dps and cfg.dps_dur > 0 and entry_show_dps(st, e) == true
end

-- The shield, read as HM reads it [src HM:379-409]. A change against an earlier valid read opens
-- the window [src HM:2319-2327]. An invalid read hides the shield line but keeps the value for the
-- next comparison, as HM does.
--
-- The maximum is read once: the shield extension writes shield_max_health when it is created and
-- never again [src minion_shield_extension.lua:38, 152-173], so a valid value is kept on the entry
-- (an invalid one is read again next time). The current value stays a game-object read on both
-- peers, as HM's: shield_health is written only when the shield takes damage
-- [src minion_shield_extension.lua:163], so until then it holds the network config's default,
-- which the Lua source doesn't show, and MinionShieldExtension:current_health() on the host
-- [src minion_shield_extension.lua:80-82] might differ from what the marker reads [hypothesis].
local function read_shield(st, e, t)
	local session_manager = st.session_manager
	local unit_spawner = st.unit_spawner
	local session = session_manager and session_manager:game_session()
	local game_object_id = unit_spawner and unit_spawner:game_object_id(e.unit)
	local shield, shield_max = nil, 0

	if session and game_object_id then
		local game_object_field = st.game_object_field

		shield = game_object_field(session, game_object_id, "shield_health")
		shield_max = e.shield_max

		if shield_max <= 0 then
			shield_max = game_object_field(session, game_object_id, "shield_max_health") or 0
			e.shield_max = shield_max
		end
	end

	if shield and shield_max > 0 then
		if e.shield >= 0 and shield ~= e.shield then
			trigger_shield(st, e, t)
		end

		e.shield = shield
		e.shield_frac = shield / shield_max
	else
		e.shield_frac = 0
	end
end

-- The baseline: the unit's own max health, read once (HM:368-377), the damage so far and the
-- shield. Damage the unit took before this read is not shown as a hit, as a marker's first update
-- takes it over [src HM:2310-2317].
local function seed_read(st, e, t)
	if e.si > 0 then
		remove_seed(st, e)
	end

	local ext = e.ext
	local max_health = ext:max_health()
	local damage = ext:damage_taken()

	if max_health < damage then
		damage = max_health
	end

	e.max_health = max_health
	e.damage = damage
	e.damage0 = damage
	e.seeded = true
	e.probe_t = t
	e.shielded = st.has_extension(e.unit, "shield_system") ~= nil

	if e.shielded then
		read_shield(st, e, t)
	end

	lb_touch(st, e)
	st.n_seeds = st.n_seeds + 1
end

-- HEALTH_ALIVE is nil: the unit died, or its health extension went away. It is a death when
-- unit_died named the unit, the extension is still the one tracked (the host keeps it after
-- kill [src health_extension.lua:232-246], a client until the unit goes [src health_system.lua:
-- 53-61, 71-84]), or the death manager owns the unit (a client whose unit lost the extension
-- before the is_dead field arrived [src minion_death_manager.lua:192;
-- unit_spawner_manager.lua:888-900]). Anything else left without a death (despawn_on_death, a
-- deleted unit) and is released at once. No health getter runs here.
local function health_gone(st, e, t, dt)
	local unit = e.unit
	local has_extension = st.has_extension
	local died = e.died_seen or has_extension(unit, "health_system") == e.ext

	if not died then
		local unit_data = has_extension(unit, "unit_data_system")

		died = unit_data and unit_data:is_owned_by_death_manager() or false
	end

	if not died or not e.seeded then
		release(st, e)

		return
	end

	-- A candidate that would draw nothing is not promoted (death_draws). With post-kill 0 and no
	-- DPS report this also leaves out the two frames in which a marker still shows such a dead bar.
	if e.state == CAND and not death_draws(st, e) then
		release(st, e)

		return
	end

	e.dying = true

	-- The marker reads max health as damage once the unit is dead, which fires its damage trigger
	-- on the death frame [src HM:2299-2307, 2560].
	local max_health = e.max_health

	if e.damage ~= max_health then
		trigger_damage(st, e, max_health, t, dt)
	elseif e.state == CAND then
		-- No change to show: the marker would open no window either.
		release(st, e)
	end
end

-- Reads the health of a live entry and fires the triggers.
local function probe(st, e, t, dt)
	local unit = e.unit

	if not alive_lookup[unit] then
		release(st, e)

		return
	end

	if not health_alive_lookup[unit] then
		health_gone(st, e, t, dt)

		return
	end

	local ext = e.ext

	-- On a client every getter reads the unit's game object, so the extension must still be the
	-- tracked one. On the host HEALTH_ALIVE and the release in Records.spawn cover it.
	if not st.is_server and st.has_extension(unit, "health_system") ~= ext then
		release(st, e)

		return
	end

	if not e.seeded then
		seed_read(st, e, t)

		return
	end

	e.probe_t = t
	st.n_probes = st.n_probes + 1

	local damage = ext:damage_taken()
	local max_health = e.max_health

	if max_health < damage then
		damage = max_health
	end

	if damage ~= e.damage then
		if not st.is_server and e.state == REC and t <= e.read_until then
			local read_until = t + CLIENT_READ_AFTER_CHANGE

			if read_until < e.read_until then
				e.read_until = read_until
			end
		end

		trigger_damage(st, e, damage, t, dt)
	end

	if e.shielded and e.state ~= FREE then
		read_shield(st, e, t)
	end

	if e.state == CAND then
		lb_touch(st, e)
	end
end

local function arm_watch(st, e, t, offsets)
	e.watch_offsets = offsets
	e.watch_k = 1
	e.watch_t0 = t
	e.watch_due = t + offsets[1]

	if e.wi == 0 then
		local n = st.n_watch + 1

		st.watch[n] = e
		st.n_watch = n
		e.wi = n
	end
end

-- ---------------------------------------------------------------------------
-- Intake
-- ---------------------------------------------------------------------------

-- One attack report on a tracked unit. Every result counts for the reads, a 0-damage shield block
-- too.
--
-- On a client the reports also colour the damage numbers, as 998ccc2's attack-report hook did for
-- the markers [src tests/Healthbars/support/client_hook.lua]: only reports with damage, the last
-- one's weak spot, critical hits OR'd within one poll (the hook ORed within one gameplay time),
-- until the next health change uses them up (trigger_damage). The host takes the colours from the
-- health extension (hit_colour) and keeps no such cache, as the hook was off there. On the host a
-- label that follows the hit zone reads it: a hit without a health change (a shield block, 0
-- damage) can name another zone, which HM reads in its next update [src HM:1436-1439]. A
-- candidate's too, as a promotion by a shield change reads none (trigger_shield). Only with the
-- flags of the current settings: an entry whose flags wait for the revision pass or its promotion
-- (trev stale) reads its zone there, in refresh_text. The host writes every report right after
-- its damage [src attack.lua:391-396].
local function on_report(st, e, t, own_hit, weakspot, critical, damage)
	if own_hit then
		e.rep_local = true
		e.own_t = t

		-- A healthbar that is not on the screen has no fade to come back from: this hit brings it up in full.
		if e.vis <= 0 or not e.in_view then
			e.cov = false
			e.cov_p = 0
			e.cov_run = 0
		end
	end

	if not st.is_server then
		if damage > 0 then
			e.hit_crit = critical or e.hit_t == t and e.hit_crit
			e.hit_ws = weakspot
			e.hit_t = t
		end
	elseif e.label_zoned and e.trev == st.cfg.rev then
		read_zone(st, e, live_ext(st, e))
	end

	if e.state == REC then
		local read_until = st.is_server and t or t + CLIENT_READ_WINDOW

		if e.read_until < read_until then
			e.read_until = read_until
		end
	elseif e.state == CAND then
		arm_watch(st, e, t, st.watch_offsets)
	end

	st.n_reports = st.n_reports + 1
end

local function boost(st)
	st.boost_left = st.n_cands
	st.n_boosts = st.n_boosts + 1
end

-- Reads from the manager's write index on, after checking the fields the poll reads
-- [src attack_report_manager.lua:29-60]. Without them the ring is not read, the sweep runs at
-- double rate, and one warning is logged.
local function bind_ring(st, manager)
	st.ring_manager = manager or false

	local ring = type(manager) == "table" and rawget(manager, "_ring_buffer")
	local write_index = type(manager) == "table" and rawget(manager, "_write_index")

	if type(ring) == "table" and type(write_index) == "number" and ring[RING_SIZE] ~= nil and
		ring[RING_SIZE + 1] == nil then
		st.ring_ok = true
		st.ring_buffer = ring
		st.ring_idx = write_index
	else
		st.ring_ok = false
		st.ring_buffer = false

		local warning = st.warning

		if not st.ring_warned and warning then
			st.ring_warned = true
			warning("Healthbars: the attack report ring is not as expected; health changes are found by the sweep only")
		end
	end
end

-- A saved healthbar width as the bars take it: a whole percent within the slider's range, 100 when unset.
-- DMF snaps only a dragged slider to its steps, so any whole number may come.
local function width_percent(value)
	return math_clamp(math_floor((value or DEFAULT_WIDTH) + 0.5), MIN_WIDTH, MAX_WIDTH)
end

Records.width_percent = width_percent

local function cover_opacity(value)
	return math_clamp(type(value) == "number" and value or DEFAULT_COVER_OPACITY, 0, MAX_COVER_OPACITY) / 100
end

-- A saved text size as a share, 1 when unset.
local function text_size(value)
	if type(value) ~= "number" then
		return 1
	end

	return math_clamp(math_floor(value + 0.5), MIN_TEXT_SIZE, MAX_TEXT_SIZE) / 100
end

-- A saved text colour (ARGB; mod:get gives a copy), or false for the template's when it is none. DMF checks no saved
-- colour.
local function text_color(value)
	if type(value) ~= "table" then
		return false
	end

	for i = 1, 4 do
		local channel = value[i]

		if type(channel) ~= "number" then
			return false
		end

		value[i] = math_clamp(math_floor(channel + 0.5), 0, 255)
	end

	return value
end

-- Whether a text's colour is fully transparent. Such a kind is hidden: it takes no room and counts for no limit.
local function transparent(color)
	return color and color[1] == 0
end

-- The texts' settings into cfg.texts, for Draw.set_texts and Numbers.set_rules.
local function read_texts(cfg, mod)
	local texts = cfg.texts or { colors = {}, sizes = {} }
	local colors = texts.colors
	local animation = mod:get("damage_number_animation")
	local limit = mod:get("damage_number_limit")

	for i = 1, #TEXT_COLOR_IDS do
		colors[i] = text_color(mod:get(TEXT_COLOR_IDS[i]))
		-- A hidden kind's size counts for no distance.
		texts.sizes[i] = transparent(colors[i]) and MIN_TEXT_SIZE / 100 or text_size(mod:get(TEXT_SIZE_IDS[i]))
	end

	texts.hide_normal = transparent(colors[1])
	texts.hide_weakspot = transparent(colors[2])
	texts.hide_critical = transparent(colors[3])
	texts.hide_report = transparent(colors[4])
	texts.hide_label = transparent(colors[5])
	texts.limit = type(limit) == "number" and limit >= 1 and math_floor(limit)
	-- The expand bonus in units, which follows the resolution; false for the template's, in pixels.
	texts.pop = animation == "off" and 0 or animation == "small" and 10
	cfg.texts = texts

	return texts
end

-- Settings the records read, from the mod and its settings. Healthbars calls it when a setting
-- or the game state changes, never per frame.
function Records.read_settings(cfg, mod)
	local full_debug = mod._psykhanium_full_debug_display == true

	-- HM removes every marker while these are set [src HM:2258-2268].
	cfg.active = not mod._inactive_outside_psykhanium and not mod._psykhanium_vanilla_only
	cfg.full_debug = full_debug
	-- _feature_enabled("show_bar") and _feature_enabled("show_dps") [src HM:171-173, 2278, 2660].
	cfg.show_bar = full_debug or mod:get("show_bar") == true
	local texts = read_texts(cfg, mod)

	cfg.show_dps = (full_debug or mod:get("show_dps") == true) and not texts.hide_report
	-- The bars' width, in percent of the template's (#191), of every enemy without its own. 100 while
	-- no bar can show: the options page then hides the slider, and the texts and indicator rows, which
	-- start at the bar's left end, are where they are without the setting.
	cfg.width_percent = cfg.show_bar and width_percent(mod:get("healthbar_width_scale")) or DEFAULT_WIDTH
	-- What a healthbar behind other enemies keeps of its strength (0 to 1), or false while the setting is off.
	cfg.cover_opacity = mod:get("fade_covered_healthbars") == true and cover_opacity(mod:get("covered_healthbar_opacity"))
	cfg.post_kill = math_clamp(mod:get("post_kill_display_duration") or DEFAULT_POST_KILL, 0, MAX_DURATION)
	cfg.dps_dur = math_clamp(mod:get("dps_report_duration") or DEFAULT_DPS_REPORT, 0, MAX_DURATION)
	-- R2's texts: _feature_enabled("show_damage_numbers") and _feature_enabled("show_armour_type")
	-- [src HM:228-230, 1325-1330], and whether any of the three texts can show.
	cfg.show_numbers = (full_debug or mod:get("show_damage_numbers") == true) and
		not (texts.hide_normal and texts.hide_weakspot and texts.hide_critical)
	cfg.show_label = (full_debug or mod:get("show_armour_type") == true) and not texts.hide_label
	cfg.text = cfg.show_numbers or cfg.show_label or cfg.show_dps
	-- Without the post-kill display the numbers go with the enemy, before its DPS report shows.
	texts.report_below = cfg.show_numbers and cfg.post_kill > 0
	-- The settings revision: the records take their text flags again when it moves.
	cfg.rev = (cfg.rev or 0) + 1
end

-- deps:
--   HudHealthBarLogic  the game's class (scripts/ui/hud/elements/hud_health_bar_logic)
--   template           the core's table (HealthbarsCore.lua): get_bar_style, bar_settings,
--                      damage_number_settings, remove_on_death_duration
--   cfg                the settings snapshot (Records.read_settings); shared with the runtime
--   dev                development knobs: force_visible, los_assume_clear; shared with the runtime
--   has_extension      ScriptUnit.has_extension
--   game_object_field  GameSession.game_object_field
--   new_array, new_map Script.new_array and Script.new_map
--   warning            function(text), for one-time warnings
--   los_policy         "settle" (default) or "fade" (the markers' pending ray counts as clear)
--   Numbers            HealthbarsNumbers.lua, the damage numbers' rules and pool
--   draws_numbers      true once the renderer draws the damage numbers (R2); until then no entry
--                      makes any
--   draws_dps          true once the renderer draws the DPS report (R2); a dying candidate is
--                      then kept for it, and the report's text is made
--   format_dps         optional, function(dps): the DPS report's text; HM's string.format by
--                      default (Records.format_dps)
--   draws_labels       true once the renderer draws the info label (R2); until then no entry has
--                      one
--   Localize           the game's Localize, for the info label (with draws_labels)
--   polls_status       true once the renderer polls the DoT and debuff indicators (R3): entries
--                      get status states, whose poll timers run and whose due ticks poll; until then
--                      no entry has one
--   draws_status       true once the indicators keep records visible (R3)
--   draws_grid         true once the renderer draws the status grid (R3)
--   next_phase         optional, function(): a new status state's poll timer; the status engine's
--                      Status.next_phase by default (a test can give a counter of its own)
-- The status engine, the slot layout and the renewing hits are the ones the template loaded
-- (template.get_status), and the template's own settings key check resolves the engine
-- (template.refresh_boss_status), so every caller of the engine passes one key.
function Records.new(deps)
	local template = deps.template
	local style = template.get_bar_style()
	local dns = template.damage_number_settings
	local new_array = deps.new_array
	local new_map = deps.new_map
	local Numbers = deps.Numbers
	local W = style.width
	local Status, Layout, Renewals = template.get_status()

	-- A literal operand in the status step's tick.
	assert(Status.POLL_INTERVAL == 0.1, "Records.new: the status engine's poll interval is not 0.1 s")

	Numbers.configure(dns)

	local st = {
		HudHealthBarLogic = deps.HudHealthBarLogic,
		Numbers = Numbers,
		bar_settings = template.bar_settings,
		cfg = deps.cfg,
		dev = deps.dev,
		has_extension = deps.has_extension,
		game_object_field = deps.game_object_field,
		warning = deps.warning or false,
		los_policy = deps.los_policy or "settle",
		draws_numbers = deps.draws_numbers == true,
		draws_dps = deps.draws_dps == true,
		format_dps = deps.format_dps or format_dps,
		draws_labels = deps.draws_labels == true,
		Localize = deps.Localize or false,
		-- The info label's texts by loc key (false: none), for one HUD (label_of); the armour types'
		-- loc keys and the enemy-name mode [src HM:186-196].
		label_cache = new_map(32),
		loc_keys = template.get_armor_type_loc_keys(),
		label_name_mode = template.LABEL_ENEMY_NAME,
		-- The hit zone HM takes when the extension names none [src HM:194, 1438].
		default_zone = template.default_hit_zone_name,
		-- The template's width, which the settings scale, and height; the width of the enemies without
		-- their own, for the renderer (Draw.new's deps.span), written in the revision step alone. Each
		-- entry has its own (fit_width).
		base_w = W,
		bar_height = template.size[2],
		span = { W = W },
		-- HM's constants: half the end cap, the gap next to the fill, the window, its fade and the
		-- removal delay of a dead bar that never took damage [src HM:83-158, 2632-2655].
		half_cap = style.cap_size[1] * 0.5,
		spacing = template.bar_settings.bar_spacing,
		window_duration = dns.visibility_delay,
		fade_duration = dns.fade_delay,
		remove_on_death = template.remove_on_death_duration,
		-- Containers.
		pool = new_array(POOL_KEEP),
		n_pool = 0,
		by_unit = new_map(256),
		cands = new_array(256),
		n_cands = 0,
		lb_head = false,
		lb_tail = false,
		recs = new_array(128),
		n_recs = 0,
		watch = new_array(64),
		n_watch = 0,
		-- Candidates that kept live damage numbers from their time as a record.
		numc = new_array(64),
		n_numc = 0,
		-- The damage numbers of every entry.
		num_pool = Numbers.new_pool(NUMBER_POOL_KEEP),
		-- The settings revision the records' text flags were last taken at (Records.update).
		trev = -1,
		watch_cursor = 1,
		due = new_array(WATCH_PER_FRAME),
		seed = new_array(256),
		n_seed = 0,
		seq = 0,
		in_pass = false,
		-- Attach state.
		bound = false,
		is_server = true,
		session_manager = false,
		unit_spawner = false,
		watch_offsets = HOST_WATCH,
		last_t = -1,
		sweep_acc = 0,
		boost_left = 0,
		ring_manager = false,
		ring_ok = false,
		ring_buffer = false,
		ring_idx = 1,
		ring_warned = false,
		-- Counters, for the harness and the tests.
		n_want = 0,
		n_created = 0,
		n_seeds = 0,
		n_probes = 0,
		n_reports = 0,
		n_ring_skips = 0,
		n_boosts = 0,
		n_promotions = 0,
		n_demotions = 0,
		-- Demotions that kept damage numbers (numc).
		n_numbered = 0,
		n_releases = 0,
		-- R3's DoT and debuff indicators. The status engine and the slot layout the template loaded,
		-- the engine's flags of what is enabled (Status.ANY, filled in place by a resolution), the
		-- template's key check (it resolves the engine when the settings or the full-debug flag
		-- changed, and returns Status.ANY [src HM:1085-1096]) and settings revision, the poll
		-- schedule's functions.
		Status = Status,
		Layout = Layout,
		-- The hits that restart a client's Time (s) (HealthbarsRenewals.lua).
		Renewals = Renewals,
		ANY = Status.ANY,
		refresh_status = template.refresh_boss_status,
		get_settings_revision = template.get_settings_revision,
		next_phase = deps.next_phase or Status.next_phase,
		wrap_timer = Status.wrap_timer,
		polls_status = deps.polls_status == true,
		draws_status = deps.draws_status == true,
		draws_grid = deps.draws_grid == true,
		-- The poll lane: the entries whose state's poll timer runs (lane_e, e.li), their states
		-- (lane_s) and those states' poll timers (lane_t), dense with swap-remove; the due ticks of a
		-- frame (s_due). The births: entries (false for a burn), their seq and their combo, to be given
		-- a state in seq order.
		lane_e = new_array(64),
		lane_s = new_array(64),
		lane_t = new_array(64),
		n_lane = 0,
		s_due = new_array(64),
		born_e = new_array(64),
		born_seq = new_array(64),
		born_c = new_array(64),
		n_born = 0,
		-- The settings revision the slots are written with, and whether the lane's slots wait for a
		-- rewrite under it; the entries with `had` and with slots that draw (g_n > 0).
		g_rev = -1,
		g_walk = false,
		n_had = 0,
		n_gdraw = 0,
		-- Counters: states made, due ticks, windows and promotions a poll made, slot writes, burns, and
		-- the records the last records pass kept visible through an active indicator alone, with no hit
		-- since the entry came, in view or not.
		n_states = 0,
		n_sticks = 0,
		n_swindows = 0,
		n_spromotions = 0,
		n_repacks = 0,
		n_burns = 0,
		n_gonly = 0,
	}

	for i = 1, WATCH_PER_FRAME do
		st.due[i] = false
	end

	for i = 1, POOL_KEEP do
		st.pool[i] = new_entry(st)
	end

	st.n_pool = POOL_KEEP

	return st
end

-- Starts tracking for one HUD: the game session's managers (game_session, unit_spawner,
-- attack_report) and whether this peer is the host. A second bind drops what the first tracked.
function Records.bind(st, is_server, session_manager, unit_spawner, attack_report)
	if st.bound then
		Records.wipe(st)
	end

	-- Labels are localized once per HUD.
	local label_cache = st.label_cache

	for key in pairs(label_cache) do
		label_cache[key] = nil
	end

	st.bound = true
	st.is_server = is_server == true
	st.session_manager = session_manager or false
	st.unit_spawner = unit_spawner or false
	st.watch_offsets = st.is_server and HOST_WATCH or CLIENT_WATCH
	st.last_t = -1
	st.sweep_acc = 0
	st.boost_left = 0
	-- Also after a spectator HUD, whose boss bars entered their states without a bind.
	st.Renewals.reset()
	bind_ring(st, attack_report)
end

-- Stops tracking: every entry goes back to the pool, which is trimmed to its usual size, and the
-- game session's managers are let go, so a finished mission's are not kept until the next bind. The
-- births go first, so no release makes a burn; the releases empty the poll lane.
function Records.wipe(st)
	local born_e = st.born_e

	for i = 1, st.n_born do
		local e = born_e[i]

		if e then
			e.bi = 0
		end

		born_e[i] = false
	end

	st.n_born = 0

	local recs = st.recs

	for i = st.n_recs, 1, -1 do
		local e = recs[i]

		recs[i] = nil
		e.ri = 0
		release(st, e)
	end

	st.n_recs = 0

	local cands = st.cands

	while st.n_cands > 0 do
		release(st, cands[st.n_cands])
	end

	st.watch_cursor = 1

	local pool = st.pool

	for i = st.n_pool, POOL_KEEP + 1, -1 do
		pool[i] = nil
	end

	if st.n_pool > POOL_KEEP then
		st.n_pool = POOL_KEEP
	end

	-- Every entry gave its numbers back at its release.
	st.Numbers.trim(st.num_pool)
	st.Renewals.reset()

	st.bound = false
	st.session_manager = false
	st.unit_spawner = false
	st.ring_manager = false
	st.ring_ok = false
	st.ring_buffer = false
end

-- A unit to track: from the health extension's init hook, the attach scan or the resync. An entry
-- the unit already has is released first, whatever follows, so a reused unit handle never keeps an
-- entry with another unit's extension.
--
-- When to read it follows the marker's on_enter [src HM:848-861]. From the init hook (seed_now
-- false) the candidate is read at the next update (the seed list), as a marker created inside the
-- extension's init takes over the damage at its first update, so spawn damage (the Karnak twins)
-- is no hit. From the scan and the resync (seed_now true) the unit already has its extension, and
-- the candidate is read at once, as such a marker reads it at creation: a hit before the next
-- update then shows. On a client that is two or three game-object reads per unit, once, as HM's
-- on_enter makes. `breed` is the unit's breed, which features_of gives with the features.
function Records.spawn(st, unit, ext, features, seed_now, breed)
	local old = st.by_unit[unit]

	if old then
		release(st, old)
	end

	if not st.bound or not st.cfg.active or not features or features.enabled ~= true then
		return nil
	end

	if not refresh_lookups() or not alive_lookup[unit] or not health_alive_lookup[unit] then
		return nil
	end

	local e = take_entry(st)
	local seq = st.seq + 1

	st.seq = seq
	e.seq = seq
	e.state = CAND
	e.unit = unit
	e.ext = ext
	e.features = features
	e.breed = breed or false
	fit_width(st, e)
	-- Created after the last update. Before the first update after bind there is no time yet;
	-- Records.update then counts every candidate as read in its frame.
	e.probe_t = st.last_t >= 0 and st.last_t or 0
	st.by_unit[unit] = e
	push_cand(st, e)
	grid_flags(st, e)

	-- Its marker makes its status state at its first update. Before the first resolution after an
	-- attach Status.ANY is all false; the revision step that follows every attach and resync
	-- (HealthbarsRuntime.lua's refresh_cfg) queues the birth then.
	if st.polls_status and e.combo > 0 and st.ANY[e.combo] then
		born_add(st, e)
	end

	if not seed_now then
		push_seed(st, e)
	elseif not st.is_server and st.has_extension(unit, "health_system") ~= ext then
		release(st, e)

		return nil
	else
		seed_read(st, e, e.probe_t)
	end

	return e
end

-- The resync's reconcile, for a unit whose bar it takes away (Healthbars.lua's reconcile_unit). The
-- world markers' path removed that marker at once [src hud_element_world_markers.lua:87-104,
-- 190-227], with no update of it in between, so a marker added since the last update made no state
-- and took no phase: a birth still queued is dropped here, not made a burn (born_release).
function Records.drop(st, unit)
	local e = st.by_unit[unit]

	if e then
		local i = e.bi

		if i > 0 then
			st.born_e[i] = false
			st.born_c[i] = 0
			e.bi = 0
		end

		release(st, e)
	end
end

function Records.has(st, unit)
	return st.by_unit[unit] ~= nil
end

function Records.entry(st, unit)
	return st.by_unit[unit]
end

-- An entry's status state's poll timer: the lane's while the state is in it (lane_add), the state's
-- own field otherwise. For the tests and the bench; nothing per frame calls it.
function Records.status_timer(st, e)
	local li = e.li

	if li > 0 then
		return st.lane_t[li]
	end

	return e.status.timer
end

-- The unit_died event. HEALTH_ALIVE is cleared right after it [src health_extension.lua:240-242;
-- health_system.lua:78-80], so a candidate gets one read at once.
function Records.on_unit_died(st, unit, t)
	local e = st.by_unit[unit]

	if e then
		e.died_seen = true

		if e.state == CAND then
			arm_watch(st, e, t, DEATH_WATCH)
		end
	end
end

-- One attack report, for a caller that has it outside the ring.
function Records.report(st, unit, t, own_hit, weakspot, critical, damage)
	local e = st.by_unit[unit]

	if e then
		on_report(st, e, t, own_hit == true, weakspot == true, critical == true, damage or 0)
	end
end

-- Reads the attack reports written since the last call [src attack_report_manager.lua:96-145]. The
-- host writes them right after the damage [src attack.lua:391-396], a client when the RPC arrives
-- [src attack_report_manager.lua:147-158]. A client's killing blow often names no unit
-- [src attack_report_manager.lua:211-226]; unit_died and the sweep cover those. A new manager (a new
-- game session under the same HUD) is read from its write index on.
--
-- On a client with a time counting from hits, for Time (s) or the warning before an effect's end, each report also goes to the status states of
-- its enemy, the entry's and a boss bar's (HealthbarsRenewals.lua). The reports of a frame are dated
-- half-way between the last update and this one: they came some time since, so after a pause (a menu,
-- the tactical overlay) the error is at most half of it, either way. The spectator HUD has no
-- Path R element to call this, so its boss bars get no hits.
function Records.poll_ring(st, manager, t, parent)
	if not st.bound then
		return
	end

	if (manager or false) ~= st.ring_manager then
		bind_ring(st, manager)

		return
	end

	if not st.ring_ok then
		return
	end

	local write_index = rawget(manager, "_write_index")
	local idx = st.ring_idx

	if idx == write_index then
		return
	end

	local count = (write_index - idx) % RING_SIZE

	if count > RING_MAX_PER_FRAME then
		st.ring_idx = write_index
		st.n_ring_skips = st.n_ring_skips + 1
		boost(st)

		return
	end

	local ring = st.ring_buffer
	local by_unit = st.by_unit
	local player_unit = parent and parent:player_unit()
	-- Gameplay time, which the buffs keep theirs in; t is the main clock.
	local hit_t = st.Status.report_time(st.is_server)
	local note, boss_states = nil, nil

	if hit_t then
		local Renewals, last_t = st.Renewals, st.last_t

		note, boss_states = Renewals.note, Renewals.BOSS_STATES

		if last_t >= 0 then
			hit_t = hit_t - (t - last_t) * 0.5
		end
	end

	-- First, so that no error below makes the next frame read the same reports again.
	st.ring_idx = write_index

	for _ = 1, count do
		local entry = ring[idx]
		local unit = entry.attacked_unit
		local e = unit and by_unit[unit]

		if e then
			local own_hit = player_unit ~= nil and entry.attacking_unit == player_unit and
				OWN_HIT_TYPES[entry.attack_type] == true

			on_report(st, e, t, own_hit, entry.hit_weakspot == true, entry.is_critical_strike == true,
				entry.damage or 0)
		end

		if note and unit then
			local status, boss = e and e.status, boss_states[unit]

			-- Without a state too: a swing can reach an enemy without a healthbar first.
			if status or not boss then
				note(status, entry, hit_t)
			end

			if boss then
				note(boss, entry, hit_t)
			end
		end

		idx = idx % RING_SIZE + 1
	end
end

-- ---------------------------------------------------------------------------
-- R3: the DoT and debuff indicators' states, polls and slots
-- ---------------------------------------------------------------------------
--
-- Each entry whose marker would have a status state has one (HM's marker.healthbars_status), made
-- in the marker's order and with its poll phase, and its poll timer runs while the marker's would.
-- A due tick polls the buffs through the one engine and writes the slot cache as the marker's
-- writer writes its widget. The markers keep their states on markers transparent or out of view,
-- so a candidate polls too.

-- The marker's gate [src HM:1393-1397; HealthbarsStatus.lua:90-97]: its timer runs while the state
-- shows an indicator, one is enabled in its categories, or its signature still holds indicators to
-- report as gone. Its inputs change only at a poll, the post-kill hide, a resolution (the revision
-- step) and a birth, each of which calls this, so the tick tests no gate.
local function lane_sync(st, e)
	local status, combo = e.status, e.combo

	if status.n > 0 or combo > 0 and (st.ANY[combo] or status.sig_n > 0) then
		if e.li == 0 then
			lane_add(st, e)
		end
	elseif e.li > 0 then
		lane_remove(st, e)
	end
end

-- The revision step's part for an entry with its new flags: its gate again, or a birth when an
-- indicator in its categories was turned on (the marker makes its state at its next update).
local function status_sync(st, e, any)
	if e.status then
		lane_sync(st, e)
	elseif e.bi == 0 and e.combo > 0 and any[e.combo] then
		born_add(st, e)
	end
end

-- The births of this update, at the status step's start, after the resolution. The markers make
-- their states at their first update with an indicator enabled in their categories
-- [src HM:1386-1391], in the order the world-marker element added them, which it keeps
-- [src hud_element_world_markers.lua:168-222, 514]: spawn order, seq (Records.spawn), for the init
-- hook and for the attach scan and the resync alike, which visit the health system's units in one
-- pairs order. So the states take their phases (Status.next_phase) in seq order, a burn its own.
-- A birth that no longer qualifies (its categories off, its unit gone, flagged for removal, its
-- breed off) makes nothing, as the marker would make nothing. A state comes from the entry's
-- spare when that is of this load. Event rate.
local function born_step(st)
	local n = st.n_born
	local born_e, born_seq, born_c = st.born_e, st.born_seq, st.born_c

	-- Insertion sort by seq: spawns come in order, a revision's births in the containers' order.
	for i = 2, n do
		local e, seq, combo = born_e[i], born_seq[i], born_c[i]
		local j = i - 1

		while j > 0 and born_seq[j] > seq do
			born_e[j + 1], born_seq[j + 1], born_c[j + 1] = born_e[j], born_seq[j], born_c[j]
			j = j - 1
		end

		born_e[j + 1], born_seq[j + 1], born_c[j + 1] = e, seq, combo
	end

	local any, next_phase = st.ANY, st.next_phase
	local Status = st.Status
	local alive = alive_lookup

	for i = 1, n do
		local e = born_e[i]

		born_e[i] = false

		if not e then
			local combo = born_c[i]

			if combo > 0 and any[combo] then
				next_phase()
				st.n_burns = st.n_burns + 1
			end
		else
			local combo = e.combo

			e.bi = 0

			if not e.status and combo > 0 and any[combo] and alive[e.unit] and not e.remove and
				e.features.enabled == true then
				local status = e.spare

				e.spare = false

				if status and status.version == Status.VERSION then
					Status.reset_state(status, e.breed or nil, next_phase())
				else
					status = Status.new_state(e.breed or nil, next_phase())
				end

				e.status = status
				st.n_states = st.n_states + 1
				lane_sync(st, e)
			end
		end
	end

	st.n_born = 0
end

-- The slot cache written as the marker's writer writes its widget [src HM:1418-1421;
-- HealthbarsLayout.lua's Layout.write_overhead], made at the first write with an indicator, with the
-- slots' places at a bar of the entry's width (Layout.overhead_grid keeps a table per bar size [src
-- HM:370]).
local function write_grid(st, e, status, rev)
	local grid = e.grid
	local Layout = st.Layout

	if not grid and status.n > 0 then
		grid = Layout.new_overhead_cache()
		e.grid = grid
	end

	set_g_n(st, e, Layout.write_overhead(grid, status, Layout.overhead_grid(e.W, st.bar_height), e.g_row, rev))
	st.n_repacks = st.n_repacks + 1
end

-- A due tick's poll [src HM:1398-1414]. The marker of a unit outside ALIVE, flagged for removal or
-- of a breed turned off runs no update [src hud_element_world_markers.lua:296-330; HM:1308-1318];
-- such an entry goes in this update's records pass or the sweep, and is not polled: the Stagger
-- provider calls Unit functions on the unit [src HM:959-966]. The buff extension is the unit's now,
-- read in the poll's own statement and never kept [src HealthbarsStatus.lua:35-37]; without one
-- the last result stays. Then the slots, under the writer's condition [src HM:1418-1421].
--
-- Once the indicators keep records visible (st.draws_status): a candidate whose poll changed the
-- signature or found an indicator becomes a record, as its marker's widget shows then [src
-- HM:1651-1664]: its numbers carry on as a record's, its label is taken if the settings moved, its
-- bar logic is made at the first promotion (promote). A changed signature opens the 5 s window, as
-- the marker's poll does [src HM:1409-1412], also when the last indicator went (the window the bar
-- shows again after its 0.35 s fade) or a kind's toggle emptied the list. An indicator found again
-- after a category came back is no change (the clear keeps the signature [src
-- HealthbarsStatus.lua:2039-2047]) and opens none: the record shows through the indicator alone.
local function poll_due(st, e, t, rev)
	local unit = e.unit

	if not alive_lookup[unit] or e.remove or e.features.enabled ~= true then
		return
	end

	local Status, status, combo = st.Status, e.status, e.combo
	local ext = combo > 0 and st.has_extension(unit, "buff_system") or nil
	local changed = Status.step(status, ext, unit, combo)
	local act = status.n > 0

	-- Only after a poll or a clear: without the extension nothing was read.
	if (Status.warn_within or status.warned) and (ext or combo == 0) then
		Status.warn_step(status, t)
	end

	e.g_act = act

	if st.draws_status and (changed or act) then
		if e.state == CAND then
			promote(st, e, t)
			st.n_spromotions = st.n_spromotions + 1
		end

		if changed then
			open_window(st, e, t)
			st.n_swindows = st.n_swindows + 1
		end
	end

	if status.dirty or status.applied_revision ~= rev or status.applied_label_row ~= e.g_row then
		write_grid(st, e, status, rev)
	end

	lane_sync(st, e)
end

-- After a revision step: every lane member whose slots were written under another settings revision
-- or label row is written again, after this frame's polls, as each marker writes after its tick
-- [src HM:1416-1421]. Only lane members can show anything: a closed gate needs n == 0, and n == 0
-- with something shown is dirty, which its poll or the hide wrote at once. The marker's write of any
-- other state only records the key. With the lane empty the walk waits for a frame with members.
local function walk_step(st, rev)
	local lane_e, lane_s = st.lane_e, st.lane_s

	st.g_walk = false

	for i = 1, st.n_lane do
		local e, status = lane_e[i], lane_s[i]

		if status.applied_revision ~= rev or status.applied_label_row ~= e.g_row then
			write_grid(st, e, status, rev)
		end
	end
end

-- The poll timers of the states whose gate is open, then their due polls [src HM:1393-1414]. Every
-- indicator off (no state, no birth) costs two reads. The engine resolves first when the settings or
-- the full-debug flag changed, through the template's own key check, as every marker's update checks
-- it. The timer arithmetic is the marker's, so a state polls in the frames its marker would; a state
-- born in this update ticks in it, as the marker's does in its first update. The polls come after
-- the tick, so a poll that changes the lane cannot disturb it; their order changes no result, as
-- polls never nest and keep nothing between them [src HealthbarsStatus.lua:35-37].
local function status_step(st, t, dt)
	if st.n_born == 0 and st.n_lane == 0 then
		return
	end

	st.refresh_status()

	if st.n_born > 0 then
		born_step(st)
	end

	local n = st.n_lane

	if n == 0 then
		return
	end

	local lane_e, lane_s, lane_t, due = st.lane_e, st.lane_s, st.lane_t, st.s_due
	local wrap_timer = st.wrap_timer
	local k = 0

	-- The timers are in lane_t (lane_add): a tick that is not due reads no state.
	for i = 1, n do
		local timer = lane_t[i] + dt

		-- Status.POLL_INTERVAL, asserted at Records.new.
		if timer < 0.1 then
			lane_t[i] = timer
		else
			lane_t[i] = wrap_timer(timer)

			local s = lane_s[i]

			s.polls = s.polls + 1
			k = k + 1
			due[k] = lane_e[i]
		end
	end

	st.n_sticks = st.n_sticks + k

	local rev = st.g_rev

	for j = 1, k do
		local e = due[j]

		due[j] = false
		poll_due(st, e, t, rev)
	end

	if st.g_walk then
		walk_step(st, rev)
	end
end

-- ---------------------------------------------------------------------------
-- Per frame
-- ---------------------------------------------------------------------------

-- When the settings revision moved: a setting, full debug or the game state changed (Healthbars.lua
-- calls read_settings then, and after a breed's switch also the resync, mod.on_setting_changed).
--
-- A candidate of a breed turned off goes now, as HM removes every marker of the breed at its next
-- update [src HM:1308-1318] (a record goes in this update's records pass). The resync gives the unit
-- a new entry when the breed is turned on again, as 998ccc2's gave it a new marker, so its damage
-- numbers, DPS report baseline and clock, bar logic and line of sight start afresh, as on the new
-- marker [src HM:866-888]. Left to the sweep, a candidate the breed came
-- back for within its 0.2 s would keep them. Backwards: a release moves the last candidate, already
-- visited, into this slot.
--
-- Then the text flags of every record. Numbered candidates get only HM's clear of numbers turned
-- off [src HM:1333-1335]; the rest waits for their promotion, as any candidate's. Every entry left
-- takes the indicators' flags again (grid_flags), as every marker does at its next update.
--
-- Every entry also takes its bar's width again (fit_width), before anything of this update makes or draws
-- a bar.
local function revision_step(st)
	st.span.W = st.base_w * st.cfg.width_percent / 100

	-- With the indicators polled: the engine resolves now, on the template's key, before any gate or
	-- birth reads Status.ANY. The lane's slots are checked against the writer's key [src
	-- HM:1418-1420] after this update's polls (walk_step): the settings revision may have moved, and
	-- an entry's label row may have moved without it (full debug flipped).
	local polls = st.polls_status
	local any = polls and st.refresh_status()

	if polls then
		st.g_rev = st.get_settings_revision()
		st.g_walk = true
	end

	local cands = st.cands

	for i = st.n_cands, 1, -1 do
		local e = cands[i]

		if e.features.enabled ~= true then
			release(st, e)
		else
			grid_flags(st, e)
			fit_width(st, e)

			if polls then
				status_sync(st, e, any)
			end
		end
	end

	local recs = st.recs

	for i = 1, st.n_recs do
		local e = recs[i]

		refresh_text(st, e)
		grid_flags(st, e)
		fit_width(st, e)

		if polls then
			status_sync(st, e, any)
		end
	end

	local numc = st.numc
	local Numbers = st.Numbers
	local pool = st.num_pool

	for i = 1, st.n_numc do
		local e = numc[i]

		if not numbers_on(st, e) then
			Numbers.clear(pool, e)
		end
	end

	st.trev = st.cfg.rev
end

-- Numbered candidates, once per update. One without numbers left (cleared, or its last one ran
-- out in the draw) leaves the list. One whose health went is read now, as the records pass reads a
-- record: its death shows in its frame, and a deleted unit (its extension goes with it
-- [src health_system.lua:53-58]) is let go before the draw could project its handle with an old
-- node index. health_gone calls no health getter, and changes only its own entry (release or
-- promote), so the loop runs backwards: a removal moves the last member, already visited, into
-- this slot.
local function numbered_step(st, t, dt)
	local n = st.n_numc

	if n == 0 then
		return
	end

	local numc = st.numc
	local health_alive = health_alive_lookup

	for i = n, 1, -1 do
		local e = numc[i]

		if e.n_num == 0 then
			remove_numc(st, e)
		elseif not health_alive[e.unit] then
			health_gone(st, e, t, dt)
		end
	end
end

-- Seeds every candidate that waits for its first read, as every marker takes over its damage at its
-- first update, with no cap [src HM:870, 2320-2326; hud_element_world_markers.lua:505-516]. A cap
-- would leave the rest for a later frame, and a hit before that would become part of their
-- baseline and open no window: a horde spawns all its minions in one frame [src
-- flood_horde_template.lua:178-193, 222-242], and a client can get a batch of them at once. A seed
-- reads two Lua fields on the host, two or three game-object fields on a client, once per enemy, as
-- the marker's first update does.
local function seed_step(st, t, dt)
	local seed = st.seed

	while st.n_seed > 0 do
		local e = seed[st.n_seed]

		remove_seed(st, e)

		local unit = e.unit

		if not alive_lookup[unit] or not health_alive_lookup[unit] or e.features.enabled ~= true then
			-- Gone, or dying before its first read: there is no baseline to show a bar from.
			release(st, e)
		elseif not st.is_server and st.has_extension(unit, "health_system") ~= e.ext then
			release(st, e)
		else
			seed_read(st, e, t)
		end
	end
end

-- Reads up to WATCH_PER_FRAME due watch entries, starting where the last frame stopped.
local function watch_step(st, t, dt)
	local n = st.n_watch

	if n == 0 then
		return
	end

	local watch = st.watch
	local due = st.due
	local cursor = st.watch_cursor
	local k = 0

	if cursor > n then
		cursor = 1
	end

	for _ = 1, n do
		local e = watch[cursor]

		cursor = cursor % n + 1

		if e.watch_due <= t then
			k = k + 1
			due[k] = e

			if k == WATCH_PER_FRAME then
				break
			end
		end
	end

	st.watch_cursor = cursor

	for i = 1, k do
		local e = due[i]

		due[i] = false

		if e.wi > 0 then
			local gen = e.gen

			probe(st, e, t, dt)

			-- Still a candidate on the list: the next checkpoint, or off the list after the last.
			if e.gen == gen and e.wi > 0 then
				local offsets = e.watch_offsets
				local next_k = e.watch_k + 1
				local offset = offsets[next_k]

				if offset then
					e.watch_k = next_k
					e.watch_due = e.watch_t0 + offset
				else
					remove_watch(st, e)
				end
			end
		end
	end
end

-- Lane B: reads the least recently read candidates, at the sweep's rate and at least every one
-- whose last read is SWEEP_PERIOD old, up to SWEEP_CAP a frame beyond the rate. A read moves a
-- candidate to the end of the list.
local function sweep_step(st, t, dt)
	local n = st.n_cands

	if n == 0 then
		st.sweep_acc = 0

		return
	end

	local rate = (st.ring_ok and 1 or 2) * (st.boost_left > 0 and 2 or 1)
	local acc = st.sweep_acc + n * (dt < SWEEP_MAX_DT and dt or SWEEP_MAX_DT) / SWEEP_PERIOD * rate
	local count = math_floor(acc)

	if count > n then
		count = n
		acc = 0
	else
		acc = acc - count
	end

	st.sweep_acc = acc

	local read_before = t - SWEEP_PERIOD
	local limit = count > SWEEP_CAP and count or SWEEP_CAP
	local probes = 0

	if limit > n then
		limit = n
	end

	-- Every path of probe that keeps a candidate reads it and moves it to the list's end.
	while probes < limit do
		local e = st.lb_head

		if not e or probes >= count and e.probe_t > read_before then
			break
		end

		probes = probes + 1

		if st.boost_left > 0 then
			st.boost_left = st.boost_left - 1
		end

		if e.features.enabled ~= true then
			release(st, e)
		else
			probe(st, e, t, dt)
		end
	end
end

local function hide_post_kill(st, e)
	-- HM's _hide_post_kill_ui [src HM:372-396]: the bar passes and the window's fade go, and the
	-- damage numbers and the info label, which stay off (refresh_text needs pk_visible) [src
	-- HM:1326-1330], and the DoT and debuff indicators with their slots (below).
	e.pk_visible = false
	e.fade = -1
	e.nums_on = false
	e.label = false
	e.label_zoned = false

	if e.n_num > 0 then
		st.Numbers.clear(st.num_pool, e)
	end

	-- The indicators' categories and label row go with the post-kill UI [src HM:1321-1324, 1329-1330],
	-- and the indicators with their slots; the signature stays [src HM:372-396]. The poll timer stops
	-- (combo 0 closes the gate). The marker's next write only records its key; this needs none.
	grid_flags(st, e)
	set_had(st, e, false)

	local status = e.status

	if status then
		st.Status.clear(status)
		st.Layout.clear_overhead_cache(e.grid, status)
		set_g_n(st, e, 0)
		e.g_act = false
		lane_sync(st, e)
	end
end

-- The death timers, a port of HM:2690-2741. The first dying frame starts the post-kill and DPS
-- timers (or the 0.5 s removal delay of a bar that never took damage); later frames count down.
-- The bar is removed once the timers ran out and the bar is empty; it is drawn in that frame once
-- more, as a removed marker is [src hud_element_world_markers.lua:277; HM:2738].
--
-- The DPS report's text is made in the first frame, once the renderer draws it (st.draws_dps), and
-- kept while its timer runs. HM makes it again in every frame it draws it, from values that no
-- longer change after the death: the damage is the max health, the baseline is the first read's,
-- and the time span is set here [src HM:592-604, 1590-1604]. It goes in the frame its timer reaches
-- 0, which HM's logic pass no longer draws [src HM:503-504].
local function death_step(st, e, dt, t, show_dps)
	if not e.death_init then
		e.death_init = true

		if e.damage_started then
			local cfg = st.cfg
			local post_kill = cfg.post_kill
			local dps = show_dps and cfg.dps_dur or 0
			local remove_t = math_max(post_kill, dps)

			e.pk_t = post_kill
			e.dps_t = dps
			e.remove_t = remove_t

			local window = e.window

			e.window = math_max(window >= 0 and window or 0, remove_t)

			if dps > 0 and st.draws_dps then
				e.dps_text = dps_text_of(st.format_dps, t - e.damage_started_t, math_max(e.damage - e.damage0, 0))
			end

			if post_kill <= 0 and dps > 0 then
				hide_post_kill(st, e)
			end
		else
			e.remove_t = st.remove_on_death
		end

		return
	end

	local post_kill = e.pk_t

	if post_kill >= 0 then
		post_kill = math_max(post_kill - dt, 0)
		e.pk_t = post_kill

		local dps = e.dps_t

		if show_dps and dps > 0 then
			dps = math_max(dps - dt, 0)
		else
			dps = 0
		end

		e.dps_t = dps
		e.remove_t = math_max(post_kill, dps)

		if dps <= 0 then
			e.dps_text = false
		end

		if post_kill <= 0 and dps > 0 and e.pk_visible then
			hide_post_kill(st, e)
		end
	else
		e.remove_t = e.remove_t - dt
	end

	if e.remove_t <= 0 and e.fh == 0 then
		e.remove = true
	end
end

-- One frame of every record, in seq order, compacting recs in place.
local function records_pass(st, dt, t)
	local recs = st.recs
	local n = st.n_recs
	local cfg = st.cfg
	local full_debug = cfg.full_debug
	local show_bar = cfg.show_bar
	-- Whether a text can show: without it no text field is read here.
	local text = cfg.text
	-- Whether an indicator can keep a record visible: one shows on some entry (its gate is open, so
	-- it is in the lane) or a record still had one. Without it no R3 field is read here. Only this
	-- pass's releases and hides change either count, and they only take indicators away.
	local status_on = st.draws_status and (st.n_lane > 0 or st.n_had > 0)
	-- Whether a slot cache draws something: without it no grid field is read here.
	local grid = st.draws_grid and st.n_gdraw > 0
	local is_server = st.is_server
	local force_visible = st.dev.force_visible
	local fade_duration = st.fade_duration
	local alive = alive_lookup
	local health_alive = health_alive_lookup
	local kept = 0
	local want = 0
	-- Records kept visible through an active indicator alone, with no hit since the entry came, in
	-- view or not: the pass does not know what is in view (the draw decides it).
	local gonly = 0
	-- The host's reads this pass, added to st.n_probes once at the end.
	local host_probes = 0

	st.in_pass = true

	for i = 1, n do
		local e = recs[i]
		local unit = e.unit
		local features = e.features

		if e.remove or not alive[unit] or features.enabled ~= true then
			e.ri = 0
			release(st, e)
		else
			if not e.dying and not health_alive[unit] then
				health_gone(st, e, t, dt)
			end

			-- Reads. The host reads every record every frame, as the marker does; its read is a Lua
			-- field [src health_extension.lua:75-77], and HEALTH_ALIVE, checked above, keeps the
			-- extension the tracked one. A client reads in lane A and in report windows.
			if e.state == REC and is_server then
				if not e.dying then
					local damage = e.ext:damage_taken()
					local max_health = e.max_health

					if max_health < damage then
						damage = max_health
					end

					e.probe_t = t
					host_probes = host_probes + 1

					if damage ~= e.damage then
						trigger_damage(st, e, damage, t, dt)
					end
				end

				if e.shielded then
					read_shield(st, e, t)
				end
			elseif e.state == REC and (t <= e.read_until or t >= e.next_probe) then
				if e.dying then
					if e.shielded then
						read_shield(st, e, t)
					end
				else
					probe(st, e, t, dt)
				end

				if e.state == REC then
					e.next_probe = t + PROBE_INTERVAL
				end
			end
		end

		if e.state == REC then
			-- The bar: the marker gives its logic the health every frame [src HM:2627-2630]; without new
			-- fractions the last geometry stays, as the marker's style keeps it. A settled logic (its
			-- last update gave no fractions) given the same health again gives none either: no
			-- animation runs and nothing set _update_bars, and a new value is the only way to start one
			-- [src hud_health_bar_logic.lua:41-75, 77-88, 93-131, 133-167]. So that update is skipped;
			-- it would only move the logic's own alpha fade, which the bar does not use (HM never reads
			-- it). The geometry is the same frame for frame [measured offline: test_r_parity's twin].
			local health = 0

			if not e.dying then
				local max_health = e.max_health

				if max_health > 0 then
					-- math_max(0, 1 - damage / max_health) [src HM:2307], without the call.
					health = 1 - e.damage / max_health

					if health < 0 then
						health = 0
					end
				end
			end

			if health ~= e.logic_health or not e.settled then
				local logic = e.logic

				e.logic_health = health
				logic:update(dt, t, health)

				local fh, fg = logic:animated_health_fractions()

				if fh and fg then
					layout(st, e, fh, fg)
					e.settled = false
				else
					e.settled = true
				end
			end

			-- Line of sight [src HM:2677-2688]; a ray without a result for too long counts as lost.
			if e.los_on then
				if e.los_blocked then
					e.los = math_max(e.los - dt * LOS_SPEED, 0)
				else
					e.los = math_min(e.los + dt * LOS_SPEED, 1)
				end
			end

			if e.los_pend and t - e.los_pend_t > LOS_PENDING_TIMEOUT then
				e.los_pend = false
			end

			if e.dying then
				death_step(st, e, dt, t, cfg.show_dps and (full_debug or features.show_dps == true))
			end

			-- What the bar shows, after the death step, so a post-kill hide applies this frame
			-- [src HM:2660-2672, 2700-2708].
			local bar_on = e.pk_visible and (full_debug or features.show_healthbar == true) and show_bar or false
			local shield_frac = e.shield_frac

			e.bar_on = bar_on
			e.w_s = bar_on and shield_frac > 0 and e.W * math_clamp(shield_frac, 0, 1) or 0

			-- Window and fade, a port of the marker's visibility rules with their DoT and debuff
			-- indicators' branch [src HM:1643-1692]: while the post-kill or DPS timer runs, `had`
			-- (the marker's _had_active_debuff) follows the indicators; else an active indicator
			-- keeps the record visible, stops a fade and leaves the window as it is, not counted
			-- down; when the last one went, `had` starts the 0.35 s fade, and the window its poll
			-- opened shows the bar again once the fade ends. The death step's post-kill hide came
			-- first, as the marker's death branch comes before its visibility [src HM:1590-1641].
			if force_visible and e.window < 1 then
				e.window = 1
			end

			local act = status_on and e.g_act
			local vis

			if e.pk_t > 0 or e.dps_t > 0 then
				e.fade = -1
				vis = 1

				if status_on and e.had ~= act then
					set_had(st, e, act)
				end
			elseif act then
				e.fade = -1
				vis = 1

				if not e.had then
					set_had(st, e, true)
				end

				if not e.damage_started then
					gonly = gonly + 1
				end
			else
				if status_on and e.had then
					set_had(st, e, false)
					e.fade = fade_duration
				end

				local window = e.window
				local had_window = window >= 0

				if had_window then
					window = window - dt

					if window >= 0 then
						e.window = window
					else
						e.window = -1
						e.fade = fade_duration
					end
				end

				local fade = e.fade

				if fade >= 0 then
					fade = fade - dt
					e.fade = fade >= 0 and fade or -1
					vis = math_clamp(fade / fade_duration, 0, 1)
				elseif had_window then
					vis = 1
				else
					vis = 0
				end
			end

			e.vis = vis
			e.alpha = e.los * vis

			-- What the draw has to see: a visible bar, DPS report, label or status slot, or damage
			-- numbers, whose timers advance while the record is in view whatever it shows
			-- (HealthbarsDraw.lua).
			if vis > 0 and (bar_on or text and (e.dps_text or e.label) or grid and e.g_n > 0) or
				text and e.n_num > 0 then
				want = want + 1
			end

			-- Hysteresis: a second with nothing to show and nothing running, then back to the
			-- candidates, in a frame that read it (on a client, lane A's next read), so the sweep
			-- can count it as visited. A record with an active indicator stays, as the marker's
			-- widget stays visible, in view or not.
			if e.window < 0 and e.fade < 0 and not e.dying and e.settled and t >= e.read_until and not act then
				local quiet = e.quiet_t + dt

				if quiet >= HYSTERESIS and e.probe_t == t then
					demote(st, e)
				else
					e.quiet_t = quiet
				end
			else
				e.quiet_t = 0
			end
		end

		if e.state == REC then
			kept = kept + 1
			recs[kept] = e
			e.ri = kept
		end
	end

	for i = kept + 1, n do
		recs[i] = nil
	end

	st.n_recs = kept
	st.n_want = want
	st.n_gonly = gonly
	st.n_probes = st.n_probes + host_probes
	st.in_pass = false
end

-- One frame: the text flags if the settings changed, the numbered candidates, seeds, the watch
-- list, the sweep, the DoT and debuff indicators' polls, then every record. Call Records.poll_ring
-- first. The polls come after every read and before the records pass, as the marker's status block
-- comes before its death branch and visibility [src HM:1379-1421, 1590-1692].
function Records.update(st, dt, t)
	if not st.bound or not st.cfg.active or not refresh_lookups() then
		return
	end

	local last_t = st.last_t

	if last_t < 0 then
		-- The first update after bind. The attach scan read its candidates before there was an
		-- update time, so their reads count as this frame's: lane B goes on at its rate instead of
		-- finding every one of them overdue at once. Once per HUD.
		local cands = st.cands

		for i = 1, st.n_cands do
			cands[i].probe_t = t
		end
	elseif t - last_t > GAP_BOOST then
		boost(st)
	end

	st.last_t = t

	if st.trev ~= st.cfg.rev then
		revision_step(st)
	end

	numbered_step(st, t, dt)
	seed_step(st, t, dt)

	if st.dev.force_visible then
		local cands = st.cands
		local i = 1

		while i <= st.n_cands do
			local e = cands[i]

			if e.seeded then
				promote(st, e, t)
			else
				i = i + 1
			end
		end
	end

	watch_step(st, t, dt)
	sweep_step(st, t, dt)
	status_step(st, t, dt)
	records_pass(st, dt, t)
end

return Records
