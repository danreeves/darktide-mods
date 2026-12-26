--- The enemies the healthbar HUD element tracks: whether a healthbar shows, with what values, and when it goes.
-- An entry is a candidate (nothing to show) or a record (its healthbar may be visible). A health or shield change or a
-- DoT or debuff makes a candidate a record; after a second with nothing to show it goes back.
-- Health is read only where it can change: a record every frame on the host and every 0.1 s on a client, a candidate
-- after an attack report or a death, and by a sweep about every 0.2 s for changes without a report.
-- HealthbarsRuntime.lua runs it, and the sight, cover and draw files work on its entries.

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

--- Entry states: free (in the pool), candidate and record.
local FREE = 0
local CAND = 1
local REC = 2

Records.FREE = FREE
Records.CAND = CAND
Records.REC = REC

--- Entries and damage numbers that the pools keep after a detach.
local POOL_KEEP = 64
local NUMBER_POOL_KEEP = 64
--- Reads of the watch list per frame at most.
local WATCH_PER_FRAME = 32
--- AttackReportManager's ring. More new reports than RING_MAX_PER_FRAME are skipped, and the sweep speeds up instead.
local RING_SIZE = 2048
local RING_MAX_PER_FRAME = 256
--- The sweep reads each candidate again within SWEEP_PERIOD plus one frame, the least recently read first.
-- A frame reads at most its share or SWEEP_CAP, whichever is more. So after a hidden HUD, when every read is overdue,
-- they spread over several frames. SWEEP_MAX_DT limits the share of a long frame.
local SWEEP_PERIOD = 0.2
local SWEEP_MAX_DT = 1 / 30
local SWEEP_CAP = 32
--- Client only: a record is read every PROBE_INTERVAL, and every frame for CLIENT_READ_WINDOW after an attack report.
-- Once the change is seen, only for CLIENT_READ_AFTER_CHANGE more.
local PROBE_INTERVAL = 0.1
local CLIENT_READ_WINDOW = 0.35
local CLIENT_READ_AFTER_CHANGE = 0.1
--- Seconds after an attack report or a death at which a candidate is read.
-- The host applies the damage before it writes the report, so one read is enough there.
local HOST_WATCH = { 0 }
local CLIENT_WATCH = { 0, 0.1, 0.3 }
local DEATH_WATCH = { 0 }
--- Seconds with nothing to show after which a record becomes a candidate again.
local HYSTERESIS = 1
--- After this many seconds without an update (a hidden HUD) reports may be lost, so the sweep speeds up.
local GAP_BOOST = 0.5
--- Line of sight: the fade per second, how long a ray's result is reused, and when a ray counts as lost.
local LOS_SPEED = 10
local LOS_FRESH = 1
local LOS_PENDING_TIMEOUT = 0.5
--- Seconds: the default post-kill and DPS report durations, and the maximum of both.
local DEFAULT_POST_KILL = 1
local DEFAULT_DPS_REPORT = 3
local MAX_DURATION = 10
--- Healthbar width, in percent of the template's.
local DEFAULT_WIDTH = 100
local MIN_WIDTH = 50
local MAX_WIDTH = 150
--- What a healthbar behind other enemies keeps of its strength, in percent.
local DEFAULT_COVER_OPACITY = 40
local MAX_COVER_OPACITY = 90
--- Range of the text size sliders, in percent.
local MIN_TEXT_SIZE = 50
local MAX_TEXT_SIZE = 200
--- The texts' settings by kind, in the order of HealthbarsDraw.lua's slots.
local TEXT_SIZE_IDS = {
	"damage_number_normal_size", "damage_number_weakspot_size", "damage_number_critical_size", "dps_report_size",
	"info_label_size",
}
local TEXT_COLOR_IDS = {
	"damage_number_normal_color", "damage_number_weakspot_color", "damage_number_critical_color", "dps_report_color",
	"info_label_color",
}
--- Attack types that count as the local player's own hit.
local OWN_HIT_TYPES = {
	melee = true,
	ranged = true,
}

--- ALIVE and HEALTH_ALIVE, fetched again at every spawn and update, as each game session has a new ALIVE table.
local alive_lookup, health_alive_lookup

--- Fetches ALIVE and HEALTH_ALIVE.
-- treturn: bool whether both exist
local function refresh_lookups()
	alive_lookup = ALIVE
	health_alive_lookup = HEALTH_ALIVE

	return alive_lookup ~= nil and health_alive_lookup ~= nil
end

--- Resets an entry, except `gen` and the status state and slot cache it keeps for reuse.
-- Every field needs its place in new_entry too. In the timers -1 means none.
-- tab: e entry
local function reset_entry(e)
	e.state = FREE
	e.seq = 0
	e.unit = false
	e.ext = false
	e.features = false
	e.breed = false
	-- Index in cands, recs, watch, seed and numc, 0 = not in it
	e.ci = 0
	e.ri = 0
	e.wi = 0
	e.si = 0
	e.ni = 0
	-- Neighbours in the sweep's list
	e.lb_prev = false
	e.lb_next = false
	-- damage is the last read, capped at max_health; damage0 is the first, which the DPS report leaves out
	e.seeded = false
	e.max_health = 0
	e.damage = 0
	e.damage0 = 0
	e.probe_t = 0
	e.shielded = false
	e.shield = -1
	-- 0 = not read yet
	e.shield_max = 0
	e.shield_frac = 0
	e.watch_offsets = HOST_WATCH
	e.watch_k = 0
	e.watch_t0 = 0
	e.watch_due = 0
	e.read_until = -1
	e.next_probe = 0
	e.died_seen = false
	-- An own melee or ranged hit, for HealthbarsSight.lua
	e.rep_local = false
	-- The time of the last one, and the fade behind other enemies (HealthbarsCover.lua)
	e.own_t = -1000
	e.cov = false
	e.cov_p = 0
	e.cov_run = 0
	e.cov_look = -1
	-- The bar in UI units: its logic, the last health given to that (-1 = none), fractions, width, left end, geometry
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
	-- Seconds left: window after a change, fade after the window; remove_t, pk_t (post-kill) and dps_t once it is dying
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
	-- Line of sight, with HealthbarsSight.lua: los fades from 0 to 1, los_t is the time of the last result, -1 = none
	e.los = 0
	e.los_on = false
	e.los_blocked = false
	e.los_age = 0
	e.los_pend = false
	e.los_pend_t = 0
	e.los_t = -1
	e.los_stale = false
	-- Written by HealthbarsDraw.lua: head node (0 = not looked up), anchor, squared distance, place on the screen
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
	-- A client's colours for the next damage number, from the attack reports; hit_t is their time, -1 = none
	e.hit_ws = false
	e.hit_crit = false
	e.hit_t = -1
	-- Texts: num_head is the newest damage number, label false without a text, trev the flags' settings revision
	e.nums_on = false
	e.num_head = false
	e.n_num = 0
	e.num_next = false
	e.label = false
	e.label_zoned = false
	e.zone = false
	e.trev = -1
	e.dps_text = false
	-- DoTs and debuffs: spare is a status state from an earlier life, grid the slot cache, g_n its slots that draw.
	-- g_act: an indicator is active; had: one was in the last records_pass; li, bi: index in the poll lane and births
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

--- Creates an entry. The constructor lists every field, so the table gets its final size at once.
-- tab: st records state
-- treturn: tab entry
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

--- Appends a candidate to the sweep's list, which runs from the least to the most recently read.
-- tab: st records state
-- tab: e candidate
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

--- Takes a candidate out of the sweep's list.
-- tab: st records state
-- tab: e candidate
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

--- Moves a candidate that was just read to the end of the sweep's list.
-- tab: st records state
-- tab: e entry, ignored unless it is a candidate
local function lb_touch(st, e)
	if e.ci > 0 and st.lb_tail ~= e then
		lb_unlink(st, e)
		lb_push(st, e)
	end
end

--- Adds an entry to the candidates.
-- tab: st records state
-- tab: e entry
local function push_cand(st, e)
	local n = st.n_cands + 1

	st.cands[n] = e
	st.n_cands = n
	e.ci = n
	lb_push(st, e)
end

--- Removes a candidate. The last one takes its place.
-- tab: st records state
-- tab: e candidate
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

--- Takes an entry off the watch list. The last one takes its place.
-- tab: st records state
-- tab: e entry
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

--- Adds a candidate to the seed list, where it waits for its first read.
-- tab: st records state
-- tab: e candidate
local function push_seed(st, e)
	local n = st.n_seed + 1

	st.seed[n] = e
	st.n_seed = n
	e.si = n
end

--- Takes a candidate off the seed list. The last one takes its place.
-- tab: st records state
-- tab: e candidate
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

--- Lists a candidate that kept damage numbers from its time as a record.
-- tab: st records state
-- tab: e candidate
local function push_numc(st, e)
	local n = st.n_numc + 1

	st.numc[n] = e
	st.n_numc = n
	e.ni = n
end

--- Takes a candidate off the list of those with damage numbers. The last one takes its place.
-- tab: st records state
-- tab: e candidate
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

--- Inserts a record by seq, its spawn order, in which the draw calls and the first rays go.
-- tab: st records state
-- tab: e entry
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

--- Removes a record and keeps the order. Within records_pass it only marks it, and the pass drops it.
-- tab: st records state
-- tab: e record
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

--- Adds an entry to the poll lane, the status states whose poll timer runs.
-- There the timer is in st.lane_t, not in the state, so a tick that isn't due reads neither entry nor state.
-- tab: st records state
-- tab: e entry with a status state
local function lane_add(st, e)
	local n = st.n_lane + 1
	local status = e.status

	st.lane_e[n] = e
	st.lane_s[n] = status
	st.lane_t[n] = status.timer
	st.n_lane = n
	e.li = n
end

--- Takes an entry out of the poll lane and gives its state the timer back.
-- tab: st records state
-- tab: e entry in the lane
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

--- Queues an entry for a status state, which the next born_step creates.
-- tab: st records state
-- tab: e entry
local function born_add(st, e)
	local n = st.n_born + 1

	st.born_e[n] = e
	st.born_seq[n] = e.seq
	st.born_c[n] = e.combo
	st.n_born = n
	e.bi = n
end

--- Turns the queued birth of a released entry into a burn, which only uses up its poll phase.
-- If the unit is gone, flagged for removal or turned off, it uses up none.
-- tab: st records state
-- tab: e entry with a queued birth
local function born_release(st, e)
	local i = e.bi
	local alive = alive_lookup

	st.born_e[i] = false
	st.born_c[i] = alive and alive[e.unit] and not e.remove and e.features.enabled == true and e.combo or 0
	e.bi = 0
end

--- Sets how many slots of an entry draw something, and keeps the count of entries that have any.
-- tab: st records state
-- tab: e entry
-- int: n slots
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

--- Sets whether an entry had an active indicator, and keeps the count of those entries.
-- tab: st records state
-- tab: e entry
-- bool: had
local function set_had(st, e, had)
	if e.had ~= had then
		e.had = had
		st.n_had = st.n_had + (had and 1 or -1)
	end
end

--- Releases an entry from every container into the pool, with its damage numbers.
-- A new gen makes HealthbarsSight.lua ignore a late ray. The status state and the slot cache stay for reuse.
-- tab: st records state
-- tab: e entry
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

--- Takes an entry from the pool or creates one.
-- tab: st records state
-- treturn: tab entry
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

--- Computes the bar's geometry from its fractions.
-- Keep the expressions and their order: the parity test wants the same floats as the former world marker's.
-- tab: st records state
-- tab: e entry
-- number: fh health fraction
-- number: fg ghost fraction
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
	e.off_cap = -(W - W * fh) + st.half_cap - left
end

--- Sets an entry's bar width: the enemy's own while bars can show, else the general one.
-- A new width also recomputes the geometry, which otherwise only follows the health, and has the slots placed again.
-- tab: st records state
-- tab: e entry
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

--- Returns an entry's health as a share of its maximum.
-- tab: e entry
-- treturn: number 0 to 1
local function health_fraction(e)
	local max_health = e.max_health

	return max_health > 0 and math_max(0, 1 - e.damage / max_health) or 0
end

--- Makes the DPS report's text: damage per second, or all of the damage if it took 1 s or less.
-- func: format_dps makes the text of a number
-- number: elapsed seconds from the first damage to the death
-- number: dealt damage while the enemy was tracked
-- treturn: string
local function dps_text_of(format_dps, elapsed, dealt)
	return format_dps(elapsed > 1 and dealt / elapsed or dealt)
end

--- Makes a DPS text. %d cuts off the decimals.
-- number: dps
-- treturn: string
local function format_dps(dps)
	return string_format("%d DPS", dps)
end

Records.dps_text_of = dps_text_of
Records.format_dps = format_dps

--- Returns an entry's health extension while it is still the unit's.
-- A removed one is deleted, and calling it or reading a field it doesn't have raises an error.
-- tab: st records state
-- tab: e entry
-- treturn: ?tab health extension
local function live_ext(st, e)
	local ext = e.ext

	if st.has_extension(e.unit, "health_system") == ext then
		return ext
	end

	return nil
end

--- Localizes a key for the info label, once per HUD.
-- tab: st records state
-- ?string: key
-- treturn: ?string text, false without a key or a translation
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

--- Returns the text of an entry's armour type, by the zone of the last hit where the breed's armour depends on it.
-- tab: st records state
-- tab: e entry
-- treturn: ?string text, false for none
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

--- Returns the info label's text: the enemy's name or its armour type.
-- tab: st records state
-- tab: e entry
-- bool: full_debug whether everything shows (Psykhanium), which always means the armour type
-- treturn: ?string text, false for none
local function label_text(st, e, full_debug)
	if not full_debug and e.features.info_label_content == st.label_name_mode then
		return label_of(st, e.breed.display_name)
	end

	return armour_label(st, e)
end

Records.label_text = label_text

--- Keeps the zone of the last hit and updates a label that follows it.
-- tab: st records state
-- tab: e entry
-- ?string: zone false if the hit named none
local function set_zone(st, e, zone)
	if zone ~= e.zone then
		e.zone = zone

		if e.label_zoned then
			e.label = armour_label(st, e)
		end
	end
end

--- Reads the zone of the last hit. Only the host has one; a client stays with the default, center_mass.
-- tab: st records state
-- tab: e entry
-- ?tab: ext live health extension
local function read_zone(st, e, ext)
	if ext and ext:last_damaging_unit() then
		set_zone(st, e, ext:last_hit_zone_name() or false)
	end
end

--- Returns whether an entry makes damage numbers.
-- tab: st records state
-- tab: e entry
-- treturn: bool
local function numbers_on(st, e)
	local cfg = st.cfg

	return st.draws_numbers and e.pk_visible and cfg.show_numbers and
		(cfg.full_debug or e.features.show_damage_numbers == true) or false
end

--- Takes a record's text flags and label from the settings, and clears numbers that were turned off.
-- Runs after a settings change, which a candidate catches up on at its promotion, never per frame.
-- tab: st records state
-- tab: e record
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

--- Takes an entry's flags for the DoT and debuff indicators from the settings.
-- combo: 2 for the DoTs plus 1 for the debuffs. g_row: the rows make room for the info label, even for an empty one.
-- tab: st records state
-- tab: e entry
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

--- Returns a damage number's colour flags and keeps the hit zone for the label.
-- They come from the health extension on the host, from the reports since the last health change on a client.
-- tab: st records state
-- tab: e entry
-- ?tab: ext live health extension
-- treturn: bool whether it hit a weakspot
-- treturn: bool whether it was critical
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

--- Makes a candidate a record.
-- A new bar starts settled at the health before the change, so this frame's update animates the change.
-- Its logic is kept until the release, as another init would not reset it.
-- tab: st records state
-- tab: e candidate
-- number: t current time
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
	-- A client's first read, spread over 0.1 s
	e.next_probe = t + PROBE_INTERVAL * (e.seq % 10 + 1) * 0.1

	if not e.logic then
		local logic = st.HudHealthBarLogic:new(st.bar_settings)
		local health = health_fraction(e)

		e.logic = logic
		logic:update(0, t, health)

		local fh, fg = logic:animated_health_fractions()

		layout(st, e, fh, fg)
		-- That update gave fractions, so the logic isn't settled yet
		e.logic_health = health
		e.settled = false
	end

	-- A candidate gets no rays, so an older result may be wrong by now. "settle" hides the bar until the next result,
	-- "fade" goes on from the old value, or fades in without one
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

--- Opens the 5 s window in which a healthbar shows.
-- A record that showed nothing got no rays, so under "settle" an old result hides it until the next one.
-- tab: st records state
-- tab: e record
-- number: t current time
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

--- Handles changed health: a candidate becomes a record, the window opens and new damage makes a damage number.
-- Uses up the attack reports' colours. A dying entry's health extension may be gone, so it is looked up again.
-- tab: st records state
-- tab: e entry
-- number: damage damage taken so far
-- number: t current time
-- number: dt frame time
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

	if not e.damage_started then
		e.damage_started = true
		e.damage_started_t = t - dt
	end
end

--- Handles a changed shield: a candidate becomes a record and the window opens.
-- tab: st records state
-- tab: e entry
-- number: t current time
local function trigger_shield(st, e, t)
	if e.state == CAND then
		promote(st, e, t)
	end

	open_window(st, e, t)
end

--- Makes a record a candidate again. It keeps its bar, its line of sight and its damage numbers.
-- Only for records_pass, which takes it out of recs.
-- tab: st records state
-- tab: e record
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

--- Returns whether an entry shows a DPS report.
-- tab: st records state
-- tab: e entry
-- treturn: bool
local function entry_show_dps(st, e)
	local cfg = st.cfg

	return cfg.show_dps and (cfg.full_debug or e.features.show_dps == true)
end

--- Returns whether a dying candidate would show anything as a record.
-- Without this check a one-shot kill could run a record through the post-kill time with nothing on screen.
-- tab: st records state
-- tab: e candidate
-- treturn: bool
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

		if st.draws_status then
			local combo = e.combo

			if combo > 0 and st.ANY[combo] then
				return true
			end
		end
	end

	return st.draws_dps and cfg.dps_dur > 0 and entry_show_dps(st, e) == true
end

--- Reads the shield. A change opens the window; an invalid read keeps the old value for the next comparison.
-- The maximum never changes, so it is read once. The host reads the game object too: before the first damage the
-- shield extension's value may be another one.
-- tab: st records state
-- tab: e entry
-- number: t current time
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

--- Takes an entry's first read as its baseline, so damage from before it shows no hit.
-- tab: st records state
-- tab: e candidate
-- number: t current time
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

--- Handles a unit that left HEALTH_ALIVE: its entry starts dying, or goes at once if it didn't die or shows nothing.
-- It died if unit_died named it, it still has the tracked health extension, or the death manager owns it.
-- Never call a health getter here, as the extension may be gone.
-- tab: st records state
-- tab: e entry
-- number: t current time
-- number: dt frame time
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

	if e.state == CAND and not death_draws(st, e) then
		release(st, e)

		return
	end

	e.dying = true

	-- The kill's hit is the health that was left
	local max_health = e.max_health

	if e.damage ~= max_health then
		trigger_damage(st, e, max_health, t, dt)
	elseif e.state == CAND then
		-- No change to show
		release(st, e)
	end
end

--- Reads an entry's health and shield and handles changes. Releases it if its unit or health extension is gone.
-- tab: st records state
-- tab: e entry
-- number: t current time
-- number: dt frame time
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

	-- A client's getters read the unit's game object, so the extension must still be the tracked one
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

--- Puts a candidate on the watch list for reads after the given delays.
-- tab: st records state
-- tab: e candidate
-- number: t current time
-- tab: offsets seconds from now, rising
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

--- Takes an attack report on an entry and has its health read soon, even after a hit without damage.
-- A client keeps the report's colours for the next damage number. On the host a label that follows the hit zone
-- reads it, as a hit without damage can name another zone.
-- tab: st records state
-- tab: e entry
-- number: t current time
-- bool: own_hit whether it is the local player's melee or ranged hit
-- bool: weakspot
-- bool: critical
-- number: damage
local function on_report(st, e, t, own_hit, weakspot, critical, damage)
	if own_hit then
		e.rep_local = true
		e.own_t = t

		-- Not on the screen, so there is no fade to come back from: this hit brings it up in full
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

--- Doubles the sweep's rate for as many reads as there are candidates.
-- tab: st records state
local function boost(st)
	st.boost_left = st.n_cands
	st.n_boosts = st.n_boosts + 1
end

--- Starts reading a manager's attack reports, from its write index on.
-- If its ring looks different, the sweep has to find the changes at double rate, and one warning is logged.
-- tab: st records state
-- ?tab: manager AttackReportManager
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

--- Rounds and limits a saved healthbar width. DMF only snaps a dragged slider, so any number may come.
-- ?number: value percent, 100 if not set
-- treturn: int percent
local function width_percent(value)
	return math_clamp(math_floor((value or DEFAULT_WIDTH) + 0.5), MIN_WIDTH, MAX_WIDTH)
end

Records.width_percent = width_percent

--- Limits the saved opacity of covered healthbars.
-- param: value percent, the default if it is no number
-- treturn: number share from 0 to 0.9
local function cover_opacity(value)
	return math_clamp(type(value) == "number" and value or DEFAULT_COVER_OPACITY, 0, MAX_COVER_OPACITY) / 100
end

--- Rounds and limits a saved text size.
-- param: value percent, 100 if it is no number
-- treturn: number share
local function text_size(value)
	if type(value) ~= "number" then
		return 1
	end

	return math_clamp(math_floor(value + 0.5), MIN_TEXT_SIZE, MAX_TEXT_SIZE) / 100
end

--- Rounds and limits a saved text colour in place. DMF checks no saved colour.
-- param: value ARGB colour, a copy from mod:get
-- treturn: ?tab colour, false if it is none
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

--- Returns whether a text's colour is fully transparent, which hides that kind of text.
-- ?tab: color ARGB colour, false for the template's
-- treturn: bool
local function transparent(color)
	return color and color[1] == 0
end

--- Reads the texts' settings into cfg.texts, for Draw.set_texts and Numbers.set_rules.
-- tab: cfg settings snapshot
-- tab: mod Healthbars mod
-- treturn: tab cfg.texts
local function read_texts(cfg, mod)
	local texts = cfg.texts or { colors = {}, sizes = {} }
	local colors = texts.colors
	local animation = mod:get("damage_number_animation")
	local limit = mod:get("damage_number_limit")

	for i = 1, #TEXT_COLOR_IDS do
		colors[i] = text_color(mod:get(TEXT_COLOR_IDS[i]))
		-- A hidden kind needs no room
		texts.sizes[i] = transparent(colors[i]) and MIN_TEXT_SIZE / 100 or text_size(mod:get(TEXT_SIZE_IDS[i]))
	end

	texts.hide_normal = transparent(colors[1])
	texts.hide_weakspot = transparent(colors[2])
	texts.hide_critical = transparent(colors[3])
	texts.hide_report = transparent(colors[4])
	texts.hide_label = transparent(colors[5])
	texts.limit = type(limit) == "number" and limit >= 1 and math_floor(limit)
	-- The expand bonus in UI units, false for the template's, which is in pixels
	texts.pop = animation == "off" and 0 or animation == "small" and 10
	cfg.texts = texts

	return texts
end

--- Reads the settings the records need. Runs at an attach and when a setting or the game state changes.
-- tab: cfg settings snapshot to fill
-- tab: mod Healthbars mod
function Records.read_settings(cfg, mod)
	local full_debug = mod._psykhanium_full_debug_display == true

	cfg.active = not mod._inactive_outside_psykhanium and not mod._psykhanium_vanilla_only
	cfg.full_debug = full_debug
	cfg.show_bar = full_debug or mod:get("show_bar") == true
	local texts = read_texts(cfg, mod)

	cfg.show_dps = (full_debug or mod:get("show_dps") == true) and not texts.hide_report
	-- 100 while no bar can show, as texts and indicators start at its left end and the options hide the slider
	cfg.width_percent = cfg.show_bar and width_percent(mod:get("healthbar_width_scale")) or DEFAULT_WIDTH
	-- false while the setting is off
	cfg.cover_opacity = mod:get("fade_covered_healthbars") == true and cover_opacity(mod:get("covered_healthbar_opacity"))
	cfg.post_kill = math_clamp(mod:get("post_kill_display_duration") or DEFAULT_POST_KILL, 0, MAX_DURATION)
	cfg.dps_dur = math_clamp(mod:get("dps_report_duration") or DEFAULT_DPS_REPORT, 0, MAX_DURATION)
	cfg.show_numbers = (full_debug or mod:get("show_damage_numbers") == true) and
		not (texts.hide_normal and texts.hide_weakspot and texts.hide_critical)
	cfg.show_label = (full_debug or mod:get("show_armour_type") == true) and not texts.hide_label
	cfg.text = cfg.show_numbers or cfg.show_label or cfg.show_dps
	-- Without a post-kill display the numbers are gone before the DPS report shows
	texts.report_below = cfg.show_numbers and cfg.post_kill > 0
	-- A new revision makes Records.update take every entry's flags again
	cfg.rev = (cfg.rev or 0) + 1
end

--- Creates the records state.
-- A part whose draws_ flag or polls_status is missing stays off. los_policy is "settle" (default) or "fade" (promote).
-- warning, format_dps and next_phase are optional.
-- tab: deps game functions, HealthbarsCore.lua's template, HealthbarsNumbers.lua, settings snapshot, development knobs
-- treturn: tab records state
function Records.new(deps)
	local template = deps.template
	local style = template.get_bar_style()
	local dns = template.damage_number_settings
	local new_array = deps.new_array
	local new_map = deps.new_map
	local Numbers = deps.Numbers
	local W = style.width
	local Status, Layout, Renewals = template.get_status()

	-- status_step compares with a literal 0.1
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
		-- Info label texts by loc key, false for none
		label_cache = new_map(32),
		loc_keys = template.get_armor_type_loc_keys(),
		label_name_mode = template.LABEL_ENEMY_NAME,
		default_zone = template.default_hit_zone_name,
		-- The template's width, and the width of enemies without their own, for HealthbarsDraw.lua
		base_w = W,
		bar_height = template.size[2],
		span = { W = W },
		half_cap = style.cap_size[1] * 0.5,
		spacing = template.bar_settings.bar_spacing,
		window_duration = dns.visibility_delay,
		fade_duration = dns.fade_delay,
		remove_on_death = template.remove_on_death_duration,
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
		-- Candidates that kept damage numbers
		numc = new_array(64),
		n_numc = 0,
		num_pool = Numbers.new_pool(NUMBER_POOL_KEEP),
		-- Settings revision the flags were last taken at
		trev = -1,
		watch_cursor = 1,
		due = new_array(WATCH_PER_FRAME),
		seed = new_array(256),
		n_seed = 0,
		seq = 0,
		in_pass = false,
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
		-- Counters for the tests and the bench, but n_want also decides whether the runtime draws
		n_want = 0,
		n_created = 0,
		n_seeds = 0,
		n_probes = 0,
		n_reports = 0,
		n_ring_skips = 0,
		n_boosts = 0,
		n_promotions = 0,
		n_demotions = 0,
		n_numbered = 0,
		n_releases = 0,
		Status = Status,
		Layout = Layout,
		Renewals = Renewals,
		-- By combo, whether an indicator is enabled; the engine changes it in place
		ANY = Status.ANY,
		refresh_status = template.refresh_boss_status,
		get_settings_revision = template.get_settings_revision,
		next_phase = deps.next_phase or Status.next_phase,
		wrap_timer = Status.wrap_timer,
		polls_status = deps.polls_status == true,
		draws_status = deps.draws_status == true,
		draws_grid = deps.draws_grid == true,
		-- The poll lane: entries, their states and poll timers. s_due: a frame's due entries.
		-- The births: entries (false for a burn), their seq and combo
		lane_e = new_array(64),
		lane_s = new_array(64),
		lane_t = new_array(64),
		n_lane = 0,
		s_due = new_array(64),
		born_e = new_array(64),
		born_seq = new_array(64),
		born_c = new_array(64),
		n_born = 0,
		-- Settings revision for the slots, and whether the lane's slots still have to be checked against it
		g_rev = -1,
		g_walk = false,
		n_had = 0,
		n_gdraw = 0,
		-- More counters. n_gonly: records that show only through an indicator, without a hit so far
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

--- Starts tracking for a HUD. A second call first drops what the first one tracked.
-- tab: st records state
-- bool: is_server whether this peer is the host
-- ?tab: session_manager Managers.state.game_session
-- ?tab: unit_spawner Managers.state.unit_spawner
-- ?tab: attack_report Managers.state.attack_report
function Records.bind(st, is_server, session_manager, unit_spawner, attack_report)
	if st.bound then
		Records.wipe(st)
	end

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
	-- Needed without a wipe too, as a spectator HUD's boss bars add states without a bind
	st.Renewals.reset()
	bind_ring(st, attack_report)
end

--- Stops tracking: empties every container, trims the pools and lets the game session's managers go.
-- The births go first, so no release makes a burn.
-- tab: st records state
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

	st.Numbers.trim(st.num_pool)
	st.Renewals.reset()

	st.bound = false
	st.session_manager = false
	st.unit_spawner = false
	st.ring_manager = false
	st.ring_ok = false
	st.ring_buffer = false
end

--- Tracks a unit. Any entry it has is released first, so a reused unit handle never keeps an old extension.
-- A unit that just spawned is read at the next update, so its spawn damage is no hit. One that was there before is
-- read at once, so a hit before the next update shows.
-- tab: st records state
-- param: unit
-- tab: ext health extension
-- ?tab: features the breed's settings
-- bool: seed_now whether to read it at once
-- ?tab: breed
-- treturn: ?tab entry, nil if the unit isn't tracked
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
	-- 0 before the first update, which sets it for every candidate
	e.probe_t = st.last_t >= 0 and st.last_t or 0
	st.by_unit[unit] = e
	push_cand(st, e)
	grid_flags(st, e)

	-- ANY can still be all false after an attach. Then the next revision_step queues the birth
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

--- Stops tracking a unit whose healthbar the resync takes away. A queued birth uses up no poll phase.
-- tab: st records state
-- param: unit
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

--- Returns whether a unit is tracked.
-- tab: st records state
-- param: unit
-- treturn: bool
function Records.has(st, unit)
	return st.by_unit[unit] ~= nil
end

--- Returns a unit's entry.
-- tab: st records state
-- param: unit
-- treturn: ?tab entry
function Records.entry(st, unit)
	return st.by_unit[unit]
end

--- Returns the poll timer of an entry's status state, wherever it is (lane_add). For the tests.
-- tab: st records state
-- tab: e entry with a status state
-- treturn: number seconds
function Records.status_timer(st, e)
	local li = e.li

	if li > 0 then
		return st.lane_t[li]
	end

	return e.status.timer
end

--- Handles unit_died. HEALTH_ALIVE is cleared only after the event, so a candidate is read at the next update.
-- tab: st records state
-- param: unit
-- number: t current time
function Records.on_unit_died(st, unit, t)
	local e = st.by_unit[unit]

	if e then
		e.died_seen = true

		if e.state == CAND then
			arm_watch(st, e, t, DEATH_WATCH)
		end
	end
end

--- Takes an attack report from a caller that has it outside the ring.
-- tab: st records state
-- param: unit
-- number: t current time
-- bool: own_hit whether it is the local player's melee or ranged hit
-- bool: weakspot
-- bool: critical
-- ?number: damage
function Records.report(st, unit, t, own_hit, weakspot, critical, damage)
	local e = st.by_unit[unit]

	if e then
		on_report(st, e, t, own_hit == true, weakspot == true, critical == true, damage or 0)
	end
end

--- Reads the attack reports since the last call. A new manager is read from its write index on.
-- A client's killing blow often names no unit; unit_died and the sweep cover those.
-- While a client counts times from hits, each report also goes to its enemy's status states (HealthbarsRenewals.lua).
-- tab: st records state
-- ?tab: manager AttackReportManager
-- number: t current time
-- ?tab: parent HUD, for the local player's unit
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
	-- Gameplay time, as the buffs keep theirs; t is main time. nil while no timer needs the hits
	local hit_t = st.Status.report_time(st.is_server)
	local note, boss_states = nil, nil

	if hit_t then
		local Renewals, last_t = st.Renewals, st.last_t

		note, boss_states = Renewals.note, Renewals.BOSS_STATES

		if last_t >= 0 then
			-- The reports came at some time since the last update, so half-way is the best guess
			hit_t = hit_t - (t - last_t) * 0.5
		end
	end

	-- First, so that no error below makes the next frame read the same reports again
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

			-- Without a state too: a swing can reach an enemy without a healthbar first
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

--- Puts an entry into the poll lane or takes it out.
-- It belongs there while it shows an indicator, one is enabled for it, or the next poll has to report one as gone.
-- The tick doesn't check that, so call this after every change of it.
-- tab: st records state
-- tab: e entry with a status state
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

--- After a settings change: checks an entry's place in the poll lane, or queues its birth if it needs a state now.
-- tab: st records state
-- tab: e entry
-- tab: any st.ANY
local function status_sync(st, e, any)
	if e.status then
		lane_sync(st, e)
	elseif e.bi == 0 and e.combo > 0 and any[e.combo] then
		born_add(st, e)
	end
end

--- Creates the status states of the queued births in seq order, as each takes the next poll phase.
-- A burn only takes its phase; a birth that no longer qualifies takes none.
-- tab: st records state
local function born_step(st)
	local n = st.n_born
	local born_e, born_seq, born_c = st.born_e, st.born_seq, st.born_c

	-- Insertion sort by seq, as spawns already come in order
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

--- Writes an entry's indicators into its slot cache, which is created with the first one.
-- tab: st records state
-- tab: e entry
-- tab: status its status state
-- int: rev settings revision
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

--- Polls an entry's buffs and writes its slots if they changed.
-- A changed or active indicator makes a candidate a record, and only a changed one opens the window.
-- A unit that is gone is never polled, as the poll calls Unit functions on it. Don't keep its buff extension either:
-- it can be gone at the next poll.
-- tab: st records state
-- tab: e entry with a status state
-- number: t current time
-- int: rev settings revision
local function poll_due(st, e, t, rev)
	local unit = e.unit

	if not alive_lookup[unit] or e.remove or e.features.enabled ~= true then
		return
	end

	local Status, status, combo = st.Status, e.status, e.combo
	local ext = combo > 0 and st.has_extension(unit, "buff_system") or nil
	local changed = Status.step(status, ext, unit, combo)
	local act = status.n > 0

	-- Only after a poll or a clear: without the extension nothing was read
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

--- After a settings change: writes the slots of the lane again that have another revision or label row.
-- An entry outside the lane shows no indicator.
-- tab: st records state
-- int: rev settings revision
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

--- Creates the queued status states, advances the poll timers and runs the due polls.
-- The polls come after the loop over the timers, as a poll can change the lane.
-- tab: st records state
-- number: t current time
-- number: dt frame time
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

	for i = 1, n do
		local timer = lane_t[i] + dt

		-- Status.POLL_INTERVAL, asserted in Records.new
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

--- After a settings change: takes every entry's flags and bar width again and releases candidates that were turned off.
-- Left to the sweep, one turned on again at once would keep its old damage numbers and baseline.
-- The candidates run backwards, as a release moves the last one into its place.
-- tab: st records state
local function revision_step(st)
	st.span.W = st.base_w * st.cfg.width_percent / 100

	-- First, as the gates and births below read Status.ANY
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

--- Checks the candidates with damage numbers: one without any left leaves the list, a dead one is handled at once.
-- So the draw never sees a deleted unit. Backwards, as a removal moves the last one into its place.
-- tab: st records state
-- number: t current time
-- number: dt frame time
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

--- Reads every candidate that waits for its first read.
-- Not limited per frame: a hit before a later read would become part of the baseline and never show.
-- tab: st records state
-- number: t current time
-- number: dt unused
local function seed_step(st, t, dt)
	local seed = st.seed

	while st.n_seed > 0 do
		local e = seed[st.n_seed]

		remove_seed(st, e)

		local unit = e.unit

		if not alive_lookup[unit] or not health_alive_lookup[unit] or e.features.enabled ~= true then
			-- Without a first read there is no baseline to show a bar from
			release(st, e)
		elseif not st.is_server and st.has_extension(unit, "health_system") ~= e.ext then
			release(st, e)
		else
			seed_read(st, e, t)
		end
	end
end

--- Reads up to WATCH_PER_FRAME due entries of the watch list, going on where the last frame stopped.
-- tab: st records state
-- number: t current time
-- number: dt frame time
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

			-- Still on the list: the next read, or off it after the last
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

--- The sweep: reads the least recently read candidates, this frame's share and any that is overdue.
-- tab: st records state
-- number: t current time
-- number: dt frame time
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

	-- probe must release or promote a candidate or move it to the list's end, or this would read it again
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

--- Ends the post-kill display while the DPS report goes on. Nothing it hides comes back.
-- tab: st records state
-- tab: e dying record
local function hide_post_kill(st, e)
	e.pk_visible = false
	e.fade = -1
	e.nums_on = false
	e.label = false
	e.label_zoned = false

	if e.n_num > 0 then
		st.Numbers.clear(st.num_pool, e)
	end

	-- After pk_visible: this turns the indicators' categories off, so lane_sync stops the polls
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

--- Runs a dying record's timers and flags it for removal once they ran out and its bar is empty.
-- The first call starts them and makes the DPS report's text, as nothing in it changes after the death.
-- tab: st records state
-- tab: e dying record
-- number: dt frame time
-- number: t current time
-- bool: show_dps whether it shows a DPS report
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

--- Updates every record: health, bar, line of sight, death, visibility and whether the draw has to run.
-- tab: st records state
-- number: dt frame time
-- number: t current time
local function records_pass(st, dt, t)
	local recs = st.recs
	local n = st.n_recs
	local cfg = st.cfg
	local full_debug = cfg.full_debug
	local show_bar = cfg.show_bar
	-- Whether any text, indicator (status_on) or slot (grid) can show. If not, its fields are never read here
	local text = cfg.text
	local status_on = st.draws_status and (st.n_lane > 0 or st.n_had > 0)
	local grid = st.draws_grid and st.n_gdraw > 0
	local is_server = st.is_server
	local force_visible = st.dev.force_visible
	local fade_duration = st.fade_duration
	local alive = alive_lookup
	local health_alive = health_alive_lookup
	local kept = 0
	local want = 0
	local gonly = 0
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

			-- The host's read is a Lua field, so it reads every frame. A client reads by its timer and after reports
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
			-- A settled logic has nothing to animate without a new health value, so its update is skipped
			local health = 0

			if not e.dying then
				local max_health = e.max_health

				if max_health > 0 then
					-- health_fraction without the calls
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

			-- After the death step, so a post-kill hide applies in this frame
			local bar_on = e.pk_visible and (full_debug or features.show_healthbar == true) and show_bar or false
			local shield_frac = e.shield_frac

			e.bar_on = bar_on
			e.w_s = bar_on and shield_frac > 0 and e.W * math_clamp(shield_frac, 0, 1) or 0

			-- A dying record's timers keep it visible, then an active indicator, for which the window stands still.
			-- After the last indicator the fade runs, then the window its poll opened shows the healthbar again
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

			-- Damage numbers count whatever shows, as the draw runs their timers while the record is in view
			if vis > 0 and (bar_on or text and (e.dps_text or e.label) or grid and e.g_n > 0) or
				text and e.n_num > 0 then
				want = want + 1
			end

			-- A candidate again, but only in a frame that read it, as the sweep takes it for just read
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

--- Updates everything for one frame. Call Records.poll_ring first.
-- Keep the order: the polls come after every health read and before records_pass, which uses their results.
-- tab: st records state
-- number: dt frame time
-- number: t current time
function Records.update(st, dt, t)
	if not st.bound or not st.cfg.active or not refresh_lookups() then
		return
	end

	local last_t = st.last_t

	if last_t < 0 then
		-- The attach scan read them before there was a time. Without this, all would be overdue at once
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
