-- Path R's damage numbers: the numbers of every record and numbered candidate of
-- HealthbarsRecords.lua, kept in one pool of tables of a fixed shape, and the marker's rules for
-- adding and merging them (template.update_function of 998ccc2's HealthbarMarker.lua, cited below
-- by its lines in the frozen copy tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua).
--
-- An entry's numbers are a list linked through `next` from e.num_head, newest first, which is the
-- order the marker draws them in [src HealthbarMarker.lua:533]; e.n_num counts them. A number
-- leaves a list only from its end: only the newest merges, and every number of an entry advances
-- by the same time, so an older number is never younger than a newer one [inferred
-- HealthbarMarker.lua:533-541, 1475-1504]. So there is no array per entry, no `#` and no
-- table.remove.
--
-- A number's fields are the marker's [src HealthbarMarker.lua:1476-1486]: value, time, start_t
-- (start_time), etime (expand_time), expanding (whether it has an expand_duration), shrink
-- (shrink_start_t, -1 = none), ws (hit_weakspot), crit (was_critical), and next, the next older
-- number (false = none). A free number's next is the next free one.
--
-- Nothing here requires a file or reads an engine global. A pool makes its first numbers when it is
-- created; after that a number is made only when a hit needs one and none is free, at event rate.

local Numbers = {}

local math_clamp = math.clamp

-- The marker's damage_number_settings (Numbers.configure). A hit this soon after the newest
-- number's start merges into it [src HealthbarMarker.lua:159, 1470-1473].
local MERGE = false

-- The player's settings (Numbers.set_rules): how many numbers an entry keeps at most, false for all; and the kinds of
-- hits that make no number.
local LIMIT = false
local HIDE_NORMAL = false
local HIDE_WEAKSPOT = false
local HIDE_CRITICAL = false

-- Takes the marker's damage_number_settings, so no value is typed twice. Called before a pool is
-- used (Records.new); the draw reads the rest from here.
function Numbers.configure(dns)
	MERGE = dns.add_numbers_together_timer
	Numbers.MERGE = MERGE
	Numbers.DURATION = dns.duration
	Numbers.EXPAND = dns.expand_duration
	Numbers.SHRINK = dns.shrink_duration
	-- A number starts to shrink this long after it starts [src HealthbarMarker.lua:563].
	Numbers.SHRINK_START = dns.duration - dns.shrink_duration
	Numbers.BONUS = dns.expand_bonus_scale
	Numbers.FIRST_SCALE = dns.first_hit_size_scale
	Numbers.CRIT_SCALE = dns.crit_hit_size_scale
end

-- `rules`: limit, hide_normal, hide_weakspot, hide_critical. They hold from the next hit on; the numbers that are there
-- run out within 3 s in view.
function Numbers.set_rules(rules)
	LIMIT = rules.limit
	HIDE_NORMAL = rules.hide_normal
	HIDE_WEAKSPOT = rules.hide_weakspot
	HIDE_CRITICAL = rules.hide_critical
end

local function new_number()
	return {
		value = 0, time = 0, start_t = 0, etime = 0, expanding = false, shrink = -1, ws = false, crit = false,
		next = false,
	}
end

-- A pool with `keep` free numbers, which it keeps through a trim. Counters: n_free + n_live ==
-- n_created, the numbers the pool holds or lent out (made, less those a trim let go); n_added and
-- n_merged, the new and the merged numbers.
function Numbers.new_pool(keep)
	local pool = {
		head = false,
		keep = keep,
		n_free = 0,
		n_live = 0,
		n_created = 0,
		n_added = 0,
		n_merged = 0,
	}

	for _ = 1, keep do
		local number = new_number()

		number.next = pool.head
		pool.head = number
	end

	pool.n_free = keep
	pool.n_created = keep

	return pool
end

-- A hit of `diff` (math.ceil of the damage's increase) on entry `e` at time `t`, with the hit's
-- weak spot and critical flags; `max_health` caps a merged value. The marker's rules
-- [src HealthbarMarker.lua:1464-1504]:
-- - a new number after a critical hit (add_on_next_number), on a critical hit, without a number, or
--   when the newest started 0.2 s ago or more;
-- - otherwise the newest takes the hit: its value grows, capped, its time and start start again
--   (so the merge window rolls), and the hit's colours replace its own; its expand state stays;
-- - after a new number, the next hit starts another one only if this one was critical.
-- And the settings': a hidden kind's hit adds nothing, and a new number in a full row lets the oldest go.
function Numbers.add(pool, e, diff, t, ws, crit, max_health)
	if crit then
		if HIDE_CRITICAL then
			return
		end
	elseif ws then
		if HIDE_WEAKSPOT then
			return
		end
	elseif HIDE_NORMAL then
		return
	end

	local latest = e.num_head

	if e.num_next or crit or not latest or not (t - latest.start_t < MERGE) then
		local number = pool.head

		if number then
			pool.head = number.next
			pool.n_free = pool.n_free - 1
		else
			number = new_number()
			pool.n_created = pool.n_created + 1
		end

		number.value = diff
		number.time = 0
		number.start_t = t
		number.etime = 0
		number.expanding = true
		number.shrink = -1
		number.ws = ws
		number.crit = crit
		number.next = latest
		e.num_head = number
		e.n_num = e.n_num + 1
		e.num_next = crit
		pool.n_live = pool.n_live + 1
		pool.n_added = pool.n_added + 1

		if LIMIT and e.n_num > LIMIT then
			local last = number

			for _ = 2, LIMIT do
				last = last.next
			end

			while last.next do
				Numbers.drop(pool, e, last, last.next)
			end
		end
	else
		latest.value = math_clamp(latest.value + diff, 0, max_health)
		latest.time = 0
		latest.start_t = t
		latest.ws = ws
		latest.crit = crit
		pool.n_merged = pool.n_merged + 1
	end
end

-- Takes `number` out of entry `e`'s list (`prev` is the next newer number, false for the newest)
-- and back into the pool, as the marker's draw removes an expired number
-- [src HealthbarMarker.lua:535-538]. e.num_next stays: the marker writes add_on_next_number only
-- when it adds a number [src HealthbarMarker.lua:1490-1495].
function Numbers.drop(pool, e, prev, number)
	local older = number.next

	if prev then
		prev.next = older
	else
		e.num_head = older
	end

	e.n_num = e.n_num - 1
	number.next = pool.head
	pool.head = number
	pool.n_free = pool.n_free + 1
	pool.n_live = pool.n_live - 1
end

-- Every number of entry `e` back into the pool, as the marker clears its list when the numbers are
-- turned off and at the post-kill hide [src HealthbarMarker.lua:1333-1335, 378]. e.num_next stays,
-- as there.
function Numbers.clear(pool, e)
	local head = e.num_head

	if not head then
		return
	end

	local tail = head
	local count = 1

	while tail.next do
		tail = tail.next
		count = count + 1
	end

	tail.next = pool.head
	pool.head = head
	pool.n_free = pool.n_free + count
	pool.n_live = pool.n_live - count
	e.num_head = false
	e.n_num = 0
end

-- Lets go of the free numbers beyond the pool's own `keep` (at a detach, Records.wipe).
function Numbers.trim(pool)
	local keep = pool.keep
	local n_free = pool.n_free

	if n_free <= keep then
		return
	end

	if keep == 0 then
		pool.head = false
	else
		local last = pool.head

		for _ = 2, keep do
			last = last.next
		end

		last.next = false
	end

	pool.n_free = keep
	pool.n_created = pool.n_created - (n_free - keep)
end

return Numbers
