-- HealthbarsNumbers.lua on its own: the marker's rules for adding and merging damage numbers
-- (template.update_function, fixtures/legacy/HealthbarMarker_998ccc2.lua), the lists and the pool.
-- test_records.lua checks them on the records. Planted defects in a copy of the file must each fail
-- the rule checks.

local MOD_DIR = "Healthbars/scripts/mods/Healthbars/"
local PATH = MOD_DIR .. "HealthbarsNumbers.lua"

-- The module from `sources` (a mutant) or the file, configured with the marker's settings.
local function load(t, sources)
	local env = t.Env.new({ sources = sources })

	env.mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")

	local template = env:load(MOD_DIR .. "HealthbarsCore.lua")
	local Numbers = env:load(PATH)

	Numbers.configure(template.damage_number_settings)

	return Numbers, template
end

local function new_entry()
	return { num_head = false, n_num = 0, num_next = false }
end

-- An entry's values, newest first.
local function values_of(e)
	local values = {}
	local number = e.num_head

	while number do
		values[#values + 1] = number.value
		number = number.next
	end

	return values
end

-- The pool's invariants over `entries`: each list holds n_num numbers, the free list n_free, no
-- number is in two lists, and n_free + n_live == n_created.
local function check_pool(t, pool, entries)
	local seen = {}
	local live = 0

	for i = 1, #entries do
		local e = entries[i]
		local count = 0
		local number = e.num_head

		while number and count <= e.n_num do
			t.ok(not seen[number], "a number is in one list")
			seen[number] = true
			count = count + 1
			number = number.next
		end

		t.eq(count, e.n_num, "a list holds n_num numbers")
		live = live + count
	end

	local free = 0
	local number = pool.head

	while number and free <= pool.n_created do
		t.ok(not seen[number], "a free number is in no list")
		seen[number] = true
		free = free + 1
		number = number.next
	end

	t.eq(live, pool.n_live, "n_live")
	t.eq(free, pool.n_free, "n_free")
	t.eq(pool.n_free + pool.n_live, pool.n_created, "free + live == created")
end

-- The rules, as one check that a mutant must fail. Raises on the first difference.
local function check_rules(t, Numbers)
	local pool = Numbers.new_pool(4)
	local e = new_entry()
	local max = 1000

	-- The first hit: a new number, its fields as the marker's new entry.
	Numbers.add(pool, e, 100, 0, true, false, max)

	local first = e.num_head

	t.eq(e.n_num, 1)
	t.eq(first.value, 100)
	t.eq(first.time, 0)
	t.eq(first.start_t, 0)
	t.eq(first.etime, 0)
	t.eq(first.expanding, true)
	t.eq(first.shrink, -1)
	t.eq(first.ws, true)
	t.eq(first.crit, false)
	t.eq(first.next, false)
	t.eq(e.num_next, false)

	-- Less than 0.2 s after its start: the newest takes the hit. Its time starts again, its start
	-- moves, the hit's colours replace its own, the expand state stays.
	first.time = 0.15
	first.etime = 0.15
	first.expanding = false
	first.shrink = 2
	Numbers.add(pool, e, 50, 0.1999, false, false, max)
	t.eq(e.n_num, 1, "merged at 0.1999 s")
	t.eq(first.value, 150)
	t.eq(first.time, 0, "the time starts again")
	t.eq(first.start_t, 0.1999, "the window rolls")
	t.eq(first.ws, false, "the hit's weak spot")
	t.eq(first.etime, 0.15, "the expand state stays")
	t.eq(first.expanding, false)
	t.eq(first.shrink, 2)
	t.eq(pool.n_merged, 1)

	-- The rolled window: 0.3 s after the first start, but 0.1001 s after the new one, merges again;
	-- 0.2 s after that (0.5 - 0.3 is the double 0.2) starts a new number.
	Numbers.add(pool, e, 10, 0.3, false, false, max)
	t.eq(e.n_num, 1, "the window rolled")
	t.eq(first.value, 160)
	Numbers.add(pool, e, 20, 0.5, false, false, max)
	t.eq(e.n_num, 2, "0.2 s after the newest's start")
	t.same(values_of(e), { 20, 160 }, "newest first")

	-- A merge is capped at max health.
	Numbers.add(pool, e, 990, 0.6, false, false, max)
	t.same(values_of(e), { 1000, 160 }, "capped")

	-- A critical hit is a new number however soon; the hit after it is one too; then they merge.
	Numbers.add(pool, e, 30, 0.61, false, true, max)
	t.eq(e.n_num, 3, "a critical hit")
	t.eq(e.num_head.crit, true)
	t.eq(e.num_next, true)
	Numbers.add(pool, e, 5, 0.62, true, false, max)
	t.eq(e.n_num, 4, "the hit after a critical one")
	t.eq(e.num_next, false)
	Numbers.add(pool, e, 5, 0.63, false, false, max)
	t.eq(e.n_num, 4, "and the next merges")
	t.same(values_of(e), { 10, 30, 1000, 160 })
	t.eq(e.num_head.ws, false)

	-- A merge leaves num_next; a critical merge cannot happen (it is always new).
	Numbers.add(pool, e, 7, 0.64, false, true, max)
	t.eq(e.num_next, true)

	-- Drop: the newest, an inner and the oldest number; num_next stays.
	t.eq(pool.n_free, 0, "four from the pool, the fifth made")
	t.eq(pool.n_created, 5)

	local list = {}
	local number = e.num_head

	while number do
		list[#list + 1] = number
		number = number.next
	end

	Numbers.drop(pool, e, list[4], list[5])
	t.same(values_of(e), { 7, 10, 30, 1000 }, "the oldest")
	Numbers.drop(pool, e, false, list[1])
	t.same(values_of(e), { 10, 30, 1000 }, "the newest")
	Numbers.drop(pool, e, list[2], list[3])
	t.same(values_of(e), { 10, 1000 }, "an inner one")
	t.eq(e.n_num, 2)
	t.eq(e.num_next, true, "drop keeps num_next")
	t.eq(pool.n_free, 3)
	check_pool(t, pool, { e })

	-- Clear: every number back; num_next stays; a second clear does nothing.
	Numbers.clear(pool, e)
	t.eq(e.num_head, false)
	t.eq(e.n_num, 0)
	t.eq(e.num_next, true, "clear keeps num_next")
	t.eq(pool.n_free, 5)
	Numbers.clear(pool, e)
	t.eq(pool.n_free, 5)
	check_pool(t, pool, { e })

	-- With num_next still set, the next hit is new even without a number to merge into.
	Numbers.add(pool, e, 1, 20, false, false, max)
	t.eq(e.n_num, 1)
	t.eq(e.num_next, false)
	check_pool(t, pool, { e })
end

return {
	{ "the numbers take every value from the marker's damage_number_settings", function(t)
		local Numbers, template = load(t)
		local dns = template.damage_number_settings

		t.eq(Numbers.MERGE, dns.add_numbers_together_timer)
		t.eq(Numbers.MERGE, 0.2)
		t.eq(Numbers.DURATION, dns.duration)
		t.eq(Numbers.EXPAND, dns.expand_duration)
		t.eq(Numbers.SHRINK, dns.shrink_duration)
		t.eq(Numbers.SHRINK_START, dns.duration - dns.shrink_duration)
		t.eq(Numbers.SHRINK_START, 2)
		t.eq(Numbers.BONUS, dns.expand_bonus_scale)
		t.eq(Numbers.FIRST_SCALE, dns.first_hit_size_scale)
		t.eq(Numbers.CRIT_SCALE, dns.crit_hit_size_scale)
	end },

	{ "the marker's rules: new numbers, merges in a rolling 0.2 s window, critical hits, drop and clear", function(t)
		check_rules(t, load(t))
	end },

	{ "the pool makes its numbers at creation, grows at need and is trimmed back to its own", function(t)
		local Numbers = load(t)
		local pool = Numbers.new_pool(3)
		local entries = { new_entry(), new_entry() }

		t.eq(pool.n_free, 3)
		t.eq(pool.n_created, 3)
		t.eq(pool.n_live, 0)
		check_pool(t, pool, entries)

		-- Five numbers over two entries: two made at need.
		for i = 1, 5 do
			Numbers.add(pool, entries[i % 2 + 1], i, i, false, false, 1000)
		end

		t.eq(pool.n_created, 5)
		t.eq(pool.n_free, 0)
		t.eq(pool.n_live, 5)
		t.eq(pool.n_added, 5)
		check_pool(t, pool, entries)

		-- A trim with numbers out keeps every free one up to its own.
		Numbers.clear(pool, entries[1])
		Numbers.trim(pool)
		t.eq(pool.n_free, 2)
		check_pool(t, pool, entries)

		Numbers.clear(pool, entries[2])
		t.eq(pool.n_free, 5)
		Numbers.trim(pool)
		t.eq(pool.n_free, 3)
		t.eq(pool.n_created, 3)
		check_pool(t, pool, entries)

		-- Taken again from the free list, newest freed first: no number made.
		Numbers.add(pool, entries[1], 9, 9, false, false, 1000)
		t.eq(pool.n_created, 3)
		check_pool(t, pool, entries)

		-- A pool that keeps none.
		local empty = Numbers.new_pool(0)
		local e = new_entry()

		Numbers.add(empty, e, 1, 1, false, false, 1000)
		Numbers.clear(empty, e)
		Numbers.trim(empty)
		t.eq(empty.head, false)
		t.eq(empty.n_free, 0)
		t.eq(empty.n_created, 0)
		check_pool(t, empty, { e })
	end },

	{ "planted defects in the rules each fail the rule check", function(t)
		local file = assert(io.open(t.root .. PATH, "rb"))
		local text = file:read("*a"):gsub("\r\n", "\n")

		file:close()

		local mutants = {
			{ "the window closed at 0.2 s", "t - latest.start_t < MERGE", "t - latest.start_t <= MERGE" },
			{ "the window does not roll", "\t\tlatest.start_t = t\n", "" },
			{ "the time not started again", "\t\tlatest.time = 0\n", "" },
			{ "no cap", "math_clamp(latest.value + diff, 0, max_health)", "latest.value + diff" },
			{ "the merge keeps its colours", "\t\tlatest.ws = ws\n", "" },
			{ "a merge resets the expand", "\t\tlatest.time = 0\n", "\t\tlatest.time = 0\n\t\tlatest.etime = 0\n" },
			{ "a critical hit merges", "e.num_next or crit or not latest", "e.num_next or not latest" },
			{ "no new number after a critical one", "\t\te.num_next = crit\n", "\t\te.num_next = false\n" },
			{ "drop resets num_next", "\te.n_num = e.n_num - 1\n", "\te.n_num = e.n_num - 1\n\te.num_next = false\n" },
			{ "clear resets num_next", "\te.num_head = false\n\te.n_num = 0\n",
				"\te.num_head = false\n\te.n_num = 0\n\te.num_next = false\n" },
			{ "drop unlinks the wrong number", "\t\tprev.next = older\n", "\t\tprev.next = false\n" },
			{ "clear loses the tail", "\ttail.next = pool.head\n", "" },
		}

		for i = 1, #mutants do
			local name, from, to = mutants[i][1], mutants[i][2], mutants[i][3]
			local start = text:find(from, 1, true)

			t.ok(start and not text:find(from, start + 1, true), name .. ": the pattern is in the file once")

			local mutant = text:sub(1, start - 1) .. to .. text:sub(start + #from)
			local Numbers = load(t, { [PATH] = mutant })
			local ok = pcall(check_rules, t, Numbers)

			t.ok(not ok, name .. " is caught")
		end
	end },
}
