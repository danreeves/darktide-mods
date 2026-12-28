--- The damage numbers of every healthbar: one pool of number tables, and the rules for adding and merging them.
-- HealthbarsRecords.lua adds the numbers, HealthbarsDraw.lua draws and ages them and drops the expired ones.
-- An entry's numbers are a list from e.num_head, the newest first, linked through `next`; e.n_num counts them.
-- So an entry needs no array of its own, and a hit only creates a number when the pool has no free one.

local Numbers = {}

local math_clamp = math.clamp

--- Seconds after the newest number's start in which another hit merges into it (Numbers.configure).
local MERGE = false

--- The player's settings (Numbers.set_rules). LIMIT is how many numbers an entry keeps at most, false for all.
-- Hits of a HIDE_ kind make no number.
local LIMIT = false
local HIDE_NORMAL = false
local HIDE_WEAKSPOT = false
local HIDE_CRITICAL = false

--- Takes the damage number settings of HealthbarsCore.lua, which the draw reads from this table as well.
-- Records.new calls it before it creates the pool.
-- tab: dns damage_number_settings
function Numbers.configure(dns)
	MERGE = dns.add_numbers_together_timer
	Numbers.MERGE = MERGE
	Numbers.DURATION = dns.duration
	Numbers.EXPAND = dns.expand_duration
	Numbers.SHRINK = dns.shrink_duration
	Numbers.SHRINK_START = dns.duration - dns.shrink_duration
	Numbers.BONUS = dns.expand_bonus_scale
	Numbers.FIRST_SCALE = dns.first_hit_size_scale
	Numbers.CRIT_SCALE = dns.crit_hit_size_scale
end

--- Takes the player's settings. They apply from the next hit on; numbers that are already there stay.
-- tab: rules limit, hide_normal, hide_weakspot and hide_critical
function Numbers.set_rules(rules)
	LIMIT = rules.limit
	HIDE_NORMAL = rules.hide_normal
	HIDE_WEAKSPOT = rules.hide_weakspot
	HIDE_CRITICAL = rules.hide_critical
end

--- Creates a number.
-- time is its age and etime its expand time, both in seconds; shrink is the age at which it shrinks, -1 = not yet.
-- treturn: tab number
local function new_number()
	return {
		value = 0, time = 0, start_t = 0, etime = 0, expanding = false, shrink = -1, ws = false, crit = false,
		next = false,
	}
end

--- Creates a pool. Its n_created is always n_free + n_live; n_added and n_merged count since then.
-- int: keep numbers to create, which also survive a trim
-- treturn: tab pool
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

--- Adds a hit to an entry's numbers, as a new number or merged into the newest one.
-- It is a new one on or after a critical hit, without a number, or once the newest is MERGE seconds past its start.
-- A hit of a hidden kind adds nothing. Past the limit the oldest numbers go.
-- tab: pool number pool
-- tab: e entry
-- number: diff damage of the hit, rounded up
-- number: t current time
-- bool: ws whether it hit a weakspot
-- bool: crit whether it was critical
-- number: max_health cap of a merged value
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
		-- start_t moves too, so the merge window rolls on; the expand state stays
		latest.value = math_clamp(latest.value + diff, 0, max_health)
		latest.time = 0
		latest.start_t = t
		latest.ws = ws
		latest.crit = crit
		pool.n_merged = pool.n_merged + 1
	end
end

--- Takes a number out of an entry's list and puts it back into the pool.
-- e.num_next stays, as only a new number sets it.
-- tab: pool number pool
-- tab: e entry
-- ?tab: prev next newer number, false for the newest
-- tab: number number to take out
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

--- Puts all numbers of an entry back into the pool. e.num_next stays.
-- tab: pool number pool
-- tab: e entry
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

--- Lets go of the free numbers beyond the pool's `keep`.
-- tab: pool number pool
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
