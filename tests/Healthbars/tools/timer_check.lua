-- Increment 14's timer session, offline: the checks of tests/Healthbars/bench/README.md's "Protocol:
-- increment 14, timers (D1)" on what the in-game harness recorded (bench/hb_bench.lua's timer_rec and
-- census, handed out by timer_dump), against the reference timer model (support/timer_reference.lua),
-- which the game never loads; and increment 14b's: whether the hits Healthbars counts a client's Time
-- (s) from are the server's renewals (renewals, handed out by timer_dump too).
--
-- As a script, from the repository root, with the chunks the dumps' `lua` fields gave, one per file:
--   luajit tests/Healthbars/tools/timer_check.lua [--offsets] [--latency=L] [--show=N] <file> ...
--   luajit tests/Healthbars/tools/timer_check.lua --renewals [--expect=missed,false] [--show=N] <file> ...
-- It prints a summary per watch and indicator, the census's shadow when a census chunk is among the
-- files, and the first N failures (20), and exits with 1 on any failure. With --renewals it judges the
-- renewals chunks alone, a verdict per source first, and --expect names what the scene cannot avoid;
-- without, they give the census's shadow its hits. --offsets gives a window
-- its appliers' start offset in the truth bounds (Ref.START_OFFSET: a shotgun special shell's 0.3 s);
-- leave it out for a recording whose buffs the harness's hold added, at the frame's time. --latency
-- is a client's message delay L in the client bounds (0: the shadow, and a host forced to client
-- rules).
--
-- The checks, with the tolerances fixed before the session (increment 14's design, 8.3; f the
-- recording's longest frame, P the poll interval):
-- * Model, every frame of a watched indicator in Time (s): the text the state shows (its shown
--   baseline, what the writer last wrote) equals the reference's text (Ref.entry, Ref.text) on the
--   fields recorded at the state's last poll, run with the peer the engine followed, or the previous
--   poll's within a poll of the change. At each poll the engine's own value (st.time) equals the reference's.
--   Record with the setting show_time_estimate_symbol on: without its "~" every estimate fails here.
--   A client's hits go through the reference's own memory (Ref.observe) from poll to poll, so what a
--   removal does to them is the reference's rule, not the recorded state's; only at a watch's first
--   poll, or after one that was not recorded, it takes the state's hit and wait as they are.
-- * Truth, for a number: shown - rest, `rest` the time until the effect the number counts goes,
--   from the recorded removals: an indicator's last stack for a drain ("max"), the shown source's
--   removal for a window ("min", the soonest exact window at the poll). It is judged from the first
--   poll after the last add, refresh, duration change or pause change of the sources it counts, while
--   none comes before that removal, and while the source is still there. A host's number within
--   Ref.host_bounds: windows (-(o + f), 1 + P + f), drains after their window (-(n + 1)f, 1 + P + f),
--   during it (-(j + n + 1)f, 1 + P + f + I), n and j from the poll's fields; a client's number
--   within Ref.client_bounds' window bound and an estimate (~N) within its drain bound.
-- * Never "0" or "~0"; "" only where no source with stacks has a duration, or on a host whose only
--   timed sources are windows at progress 0; "?" on a host only while a source is paused (pause_kw).
-- * The census's shadow: the reference client model on the stream of buff RPCs the host sent (a
--   client's copy at no latency, starting when its message is sent) at every poll interval, against
--   the server's removals in the same stream; numbers within Ref.client_bounds with the census's
--   longest frame. As the truth check, a number is judged only while no add or renewal of the
--   entry's sources comes before that removal: a later hit moves the end, which no client can know
--   (the timer session's census: the tester's next hits renewed Empyric Shock up to 47 s past the
--   first add's window). A miss after a renewal the stream does not show (at the stack cap, an
--   applier's refresh, add_duration) is listed apart, as a client can't know of it; the toxins' are
--   always, as no hit renews them. With the renewals log of the same enemies the client also has the
--   hits noted there, each from the frame it was noted in and through the same memory, and a miss after
--   a renewal such a hit stands for is a failure (the bounds then allow the time between the two as a
--   message's delay).
--   While a removal's wait keeps that hit from counting, it does not stand for the renewal yet.
-- * The hits (--renewals), per enemy and source: a silent renewal (the real start moved, no stack
--   gained) is matched by a hit at most Check.MATCH before or after the new start; an applier that
--   starts the buff late (Ref.START_OFFSET) may have hit that much earlier (Check.late: 0.55 s for the
--   flamers). Else it is missed, as it is below the source's silent point K whatever hits there are:
--   there a running window counts from the copy's start and no hit. A renewal matched only by hits in
--   a removal's wait (the interval and Ref.REMOVAL_SLACK after it, or until a stack is gained) counts as
--   matched, and again as `in the wait`: a client's number restarts for it only when the wait is over.
--   Here it restarts sooner, as the engine reads the host's own start, which has moved.
--   A hit is false when it moved the shown window although nothing was renewed: a poll counted from it,
--   at K, and no start, by a renewal or by a stack gained, within the same times of it. One that no
--   poll counted from moved nothing: it came no later than the start, or a removal or the next hit
--   replaced it first. Only what Healthbars noted is a hit here; what a removal writes into the state is
--   none (bench/hb_bench.lua's hit_noted). What an enemy started with is not judged, nor what its end
--   or the log's leaves open.
-- * Known limits of the mod's rules, counted but no failures:
--   - Burn and Warpfire: fewer than Check.MISSED_SHARE of the renewals missed, as the flamers' damage
--     and burns keep clocks of their own (action_shoot_flamer_gas.lua:275-415);
--   - Burn and Warpfire: hits with a start at most Check.FLAME_NEAR before or after them (`beside a
--     start`). By those clocks a flame's hit comes up to that far from the burn of the same flame, so
--     the number reads too high by no more than that;
--   - Burn and Warpfire: hits at one stack more than a flamer's maximum (`above the maximum`: the most
--     stacks a matched renewal came at in this log). A critical hit adds two stacks
--     (flamer_gas_templates.lua:8-10), so it can step over that maximum, where the flamer then renews
--     nothing; a client does not know another player's maximum. Without a matched renewal it is the
--     log's most stacks, from Check.FLAME_ABOVE on, and the source is then `not tested`;
--   - these two kinds of hits make the number too high, so in the section and the shadow they can fail the
--     truth and the shadow checks all the same, but never the engine's or the model's;
--   - with --expect=missed any misses, but not of a source with none matched; with --expect=false any
--     false hits. Without a renewal the source is then `not tested`: the enemy was never staggered at K.
--
-- As a module (dofile): Check.load(chunks) -> recording, Check.run(recording, options) -> report,
-- Check.lines(report, show) -> the printed lines. options: offsets, latency, renewals, expect_missed,
-- expect_false.

local Check = {}

local here = (debug.getinfo(1, "S").source or ""):gsub("^@", "")
local Ref = dofile((here:gsub("tools[/\\]timer_check%.lua$", "support/timer_reference.lua")))

Check.Ref = Ref

-- How far a hit may be from the start it stands for: hits are dated half a frame back, buffs start on
-- the fixed frame, a proc's a frame after its hit.
Check.MATCH = 0.15

-- The sources a flamer or Purgatus renews at its own maximum, 8 to 16 stacks (so 9 is the first count
-- above one), and which share of their renewals may be missed.
Check.FLAMES = { flamer_assault = true, warp_fire = true }
Check.FLAME_MAXIMUM = 16
Check.FLAME_ABOVE = 9
Check.MISSED_SHARE = 0.05
-- How far from a flame's hit a start of the same flame may be, with weapon stats of 0.25 and more. After
-- it: the slowest burn period and the start's offset, 0.525 + 0.3 s (weapon_burninating_templates.lua:
-- 15-26; action_shoot_flamer_gas.lua:398). Before it: the first hit on an enemy just reached,
-- 0.35 + 0.4 s at the flame's full range (weapon_handling_templates.lua:305-431;
-- action_shoot_flamer_gas.lua:280), whose burn can come at once. And a frame or two.
Check.FLAME_NEAR = 0.85

-- How much later than its hit the source `name`'s start may be.
function Check.late(name)
	return math.max((Ref.START_OFFSET[name] or 0) + 0.05, Check.MATCH)
end

-- The reference's view of a recorded template (the harness's timer_template).
local function template_of(record)
	return {
		name = record.name,
		duration = record.duration or nil,
		interval = record.interval or nil,
		interval_stack_removal = record.interval_stack_removal,
		max_stacks = record.max_stacks or nil,
		max_stacks_cap = record.max_stacks_cap or nil,
		conditional_infinite_duration_func = record.pause and true or nil,
	}
end

local function sort_by_frame(list)
	table.sort(list, function(a, b)
		return a.frame < b.frame
	end)
end

-- Loading ---------------------------------------------------------------------------------------------

-- A recording from dumped chunks (tables): the section's header, its rows chunks (frames 1 to the
-- header's count, without gaps), census chunks and renewals chunks. Raises on a mismatch.
function Check.load(chunks)
	local header, rows, census, renewals = nil, {}, nil, nil

	for i = 1, #chunks do
		local chunk = chunks[i]

		if chunk.part == "header" then
			assert(not header, "timer_check: two headers")
			header = chunk
		elseif chunk.part == "rows" then
			rows[#rows + 1] = chunk
		elseif chunk.part == "census" then
			if not census then
				census = { entries = chunk.entries, sources = chunk.sources, units = chunk.units,
					poll_interval = chunk.poll_interval, longest_dt = chunk.longest_dt, full = chunk.full,
					n_events = chunk.n_events, events = {}, chunks = {} }
			end

			census.chunks[#census.chunks + 1] = chunk
		elseif chunk.part == "renewals" then
			renewals = renewals or { sources = chunk.sources, units = chunk.units, ended_t = chunk.ended_t,
				stop_reason = chunk.stop_reason, n_rows = chunk.n_rows, lost = chunk.lost, rows = {}, chunks = {} }
			renewals.chunks[#renewals.chunks + 1] = chunk
		else
			error("timer_check: a chunk of part " .. tostring(chunk.part))
		end
	end

	local recording = { census = census, renewals = renewals }

	if renewals then
		table.sort(renewals.chunks, function(a, b)
			return a.from < b.from
		end)

		local next_from = 1

		for _, chunk in ipairs(renewals.chunks) do
			assert(chunk.from == next_from, "timer_check: the renewals' rows are not all there (from " .. next_from .. ")")

			for _, row in ipairs(chunk.rows) do
				renewals.rows[#renewals.rows + 1] = { t = row[1], unit = row[2], s = row[3], stacks = row[4],
					start = row[5], hit = row[6], counted = row[7] }
			end

			next_from = chunk.to + 1
		end

		assert(#renewals.rows == renewals.n_rows, "timer_check: renewals logged " .. renewals.n_rows .. " rows, " ..
			#renewals.rows .. " dumped")
	end

	if census then
		table.sort(census.chunks, function(a, b)
			return a.from < b.from
		end)

		local next_from = 1

		for _, chunk in ipairs(census.chunks) do
			assert(chunk.from == next_from, "timer_check: the census's events are not all there (from " .. next_from .. ")")

			for _, event in ipairs(chunk.events) do
				census.events[#census.events + 1] = { t = event[1], start = event[2], unit = event[3], s = event[4],
					kind = event[5], stacks = event[6], value = event[7] }
			end

			next_from = chunk.to + 1
		end

		assert(#census.events == census.n_events, "timer_check: the census logged " .. census.n_events .. " events, " ..
			#census.events .. " dumped")
	end

	if not header then
		assert(#rows == 0, "timer_check: rows without their section's header")

		return recording
	end

	table.sort(rows, function(a, b)
		return a.from < b.from
	end)

	local t, dt, texts, polls, transitions = {}, {}, {}, {}, {}
	local next_from = 1

	for _, chunk in ipairs(rows) do
		assert(chunk.section == header.section, "timer_check: rows of section " .. tostring(chunk.section) ..
			" with the header of section " .. tostring(header.section))
		assert(chunk.from == next_from, "timer_check: frames from " .. next_from .. " are missing")

		for i = 1, #chunk.t do
			t[chunk.from + i - 1], dt[chunk.from + i - 1] = chunk.t[i], chunk.dt[i]
		end

		for _, x in ipairs(chunk.texts) do
			texts[#texts + 1] = { frame = x[1], w = x[2], e = x[3], text = x[4] }
		end

		for _, p in ipairs(chunk.polls) do
			local rows_by = {}

			for _, r in ipairs(p.rows) do
				rows_by[r[1]] = { stacks = r[2], progress = r[3], duration = r[4], start = r[5], next = r[6],
					finished = r[7], paused = r[8], hit = r[9], wait = r[10] }
			end

			polls[#polls + 1] = { frame = p.frame, w = p.w, peer = p.peer, fresh = p.fresh, on = p.on, time = p.time,
				rows = rows_by }
		end

		for _, c in ipairs(chunk.transitions) do
			transitions[#transitions + 1] = { frame = c[1], w = c[2], s = c[3], present = c[4] }
		end

		next_from = chunk.to + 1
	end

	assert(next_from - 1 == header.frames, "timer_check: " .. (next_from - 1) .. " frames dumped, the section has " ..
		tostring(header.frames))

	recording.header, recording.t, recording.dt = header, t, dt
	recording.texts, recording.polls, recording.transitions = texts, polls, transitions

	return recording
end

-- Chunks from files, each a chunk returning a table.
function Check.load_files(paths)
	local chunks = {}

	for _, path in ipairs(paths) do
		local fn = assert(loadfile(path))

		setfenv(fn, { math = math })
		chunks[#chunks + 1] = fn()
	end

	return Check.load(chunks)
end

-- Helpers --------------------------------------------------------------------------------------------

local NOT_ACTIVE = {}

-- Whether two encoded times agree: equal, or numbers of one sign within float noise.
local function same_value(a, b)
	if a == b then
		return true
	end

	if type(a) ~= "number" or type(b) ~= "number" or (a > 0) ~= (b > 0) then
		return false
	end

	return math.abs(a - b) <= 1e-6 * math.max(1, math.abs(a))
end

local function text_of(value)
	if value == NOT_ACTIVE then
		return false
	end

	return Ref.text(value)
end

-- The number a text shows and whether it is an estimate; nil for "", "?" and false.
local function number_of(text)
	if type(text) ~= "string" then
		return nil
	end

	local estimate, digits = text:match("^(~?)(%d+)$")

	if not digits then
		return nil
	end

	return tonumber(digits), estimate == "~"
end

-- A reading for Ref.source from a recorded row at gameplay time `now`. Its hit: the one the row holds,
-- or after hits_counted the one the window counts from.
local function reading_of(row, now)
	return {
		stacks = row.stacks,
		progress = row.progress,
		duration = row.duration or nil,
		start = row.start or nil,
		next = row.next or nil,
		paused = row.paused == true,
		hit = row.hit or nil,
		now = now,
	}
end

-- Puts into each row of a watch's polls (in order) the hit a client's window counts from, by the
-- reference's memory (Ref.observe) of the hits the rows hold.
local function hits_counted(polls, facts, t)
	local memory = Ref.memory()

	for _, poll in ipairs(polls) do
		if poll.fresh then
			memory = Ref.memory()
		end

		for s, row in pairs(poll.rows) do
			local f = facts[s]

			if poll.peer == "client" and f.hits and row.stacks > 0 then
				local own = memory[f.name]

				if not own then
					own = { stacks = row.stacks, start = row.start or nil, quiet_until = row.wait or nil }
					memory[f.name] = own
				end

				own.hit = row.hit or own.hit

				local reading = reading_of(row, t[poll.frame])

				Ref.observe(memory, f, reading)
				row.hit = reading.hit
			end
		end
	end
end

-- The source an entry's number counts, from its sources' results { s, facts, reading, class, seconds }
-- and its own class: the last drain to end ("max"), or the soonest window ("min": an exact one, or any
-- number when the entry's is an estimate). Nil without one.
local function counted(kind, class, results)
	local best = nil

	for _, r in ipairs(results) do
		local c, seconds = r[4], r[5]
		local counts = c == Ref.EXACT or (kind == "max" or class == Ref.ESTIMATE) and c == Ref.ESTIMATE

		if counts and (not best or kind == "max" and seconds > best[5] or kind == "min" and seconds < best[5]) then
			best = r
		end
	end

	return best
end

-- Per watch and source, the frames at which it appeared (true) or went (false), in order.
local function presence_of(recording)
	local presence = {}

	for _, c in ipairs(recording.transitions) do
		local by_w = presence[c.w] or {}

		presence[c.w] = by_w
		by_w[c.s] = by_w[c.s] or {}
		by_w[c.s][#by_w[c.s] + 1] = c
	end

	for _, by_w in pairs(presence) do
		for _, list in pairs(by_w) do
			sort_by_frame(list)
		end
	end

	return presence
end

-- Whether a source is there at frame k (its last transition at or before k), and the first frame
-- after k at which it is gone.
local function there_at(list, k)
	local here = false

	for i = 1, list and #list or 0 do
		if list[i].frame <= k then
			here = list[i].present
		else
			break
		end
	end

	return here
end

local function gone_after(list, k)
	for i = 1, list and #list or 0 do
		local c = list[i]

		if c.frame > k and not c.present then
			return c.frame
		end
	end

	return nil
end

-- The first frame after k at which none of `sources` is there.
local function all_gone_after(by_w, sources, k)
	local candidates = {}

	for _, s in ipairs(sources) do
		for _, c in ipairs(by_w and by_w[s] or {}) do
			if c.frame > k and not c.present then
				candidates[#candidates + 1] = c.frame
			end
		end
	end

	table.sort(candidates)

	for _, frame in ipairs(candidates) do
		local any = false

		for _, s in ipairs(sources) do
			if there_at(by_w and by_w[s], frame) then
				any = true

				break
			end
		end

		if not any then
			return frame
		end
	end

	return nil
end

-- The checks of a section ----------------------------------------------------------------------------

-- What one poll's reference says for entry e of watch w: its value and what the truth check needs.
local function evaluate(entry, poll, facts, now)
	local sources, results = {}, {}
	local detail = { present = {}, any_paused = false, timed = false, host_zero = true }

	for _, s in ipairs(entry.sources) do
		local row = poll.rows[s]

		if row and row.stacks > 0 then
			local f = facts[s]
			local reading = reading_of(row, now)

			sources[#sources + 1] = { f, reading }
			results[#results + 1] = { s, f, reading, Ref.source(f, reading, poll.peer, false) }
			detail.present[#detail.present + 1] = s

			if f.pause and reading.paused then
				detail.any_paused = true
			end

			if f.timed then
				detail.timed = true

				if f.drain or reading.progress > 0 then
					detail.host_zero = false
				end
			end
		end
	end

	local class, seconds = Ref.entry(entry.kind, sources, poll.peer, false)
	local value = Ref.encode(class, seconds)
	local best_s = counted(entry.kind, class, results)

	if best_s then
		local f, reading = best_s[2], best_s[3]

		detail.source, detail.n, detail.I, detail.offset = best_s[1], reading.stacks, f.interval or 0, f.offset
		detail.j = 0

		if f.drain and type(reading.start) == "number" and type(reading.next) == "number" then
			detail.j = Ref.ticks_before(reading.next, reading.start + reading.duration, f.interval)
		end
	end

	local total, longest, offset, slip = 0, 0, 0, 0

	for _, r in ipairs(results) do
		total = total + r[3].stacks
		longest = math.max(longest, r[2].interval or 0)
		offset = math.max(offset, r[2].offset)
		slip = math.max(slip, Ref.slip(r[2], r[3]))
	end

	detail.slip = slip

	detail.total, detail.longest, detail.max_offset = total, longest, offset

	return value, detail
end

-- Per watch and source, the poll frames at which an event (an add, a refresh, a duration change, a
-- pause change) showed in the recorded fields, against the watch's previous poll.
local function events_of(polls_by_w, n_src)
	local events = {}

	for w, polls in pairs(polls_by_w) do
		local by_s = {}

		events[w] = by_s

		for s = 1, n_src do
			by_s[s] = {}
		end

		local previous = nil

		for _, poll in ipairs(polls) do
			for s = 1, n_src do
				local row, before = poll.rows[s], previous and previous.rows[s]
				local event = false

				if row and row.stacks > 0 then
					if not (before and before.stacks > 0) then
						event = previous ~= nil
					else
						event = row.stacks > before.stacks or row.duration ~= before.duration or row.paused ~= before.paused or
							type(row.start) == "number" and type(before.start) == "number" and
							math.abs(row.start - before.start) > 1e-9
					end
				end

				if event then
					by_s[s][#by_s[s] + 1] = poll.frame
				end
			end

			previous = poll
		end
	end

	return events
end

-- Whether a source had an event at a poll frame in (after, upto].
local function event_between(list, after, upto)
	for _, frame in ipairs(list or {}) do
		if frame > after and frame <= upto then
			return true
		end
	end

	return false
end

-- Runs the checks of a recording's section and census, or of its renewals log alone (see the header).
-- options: offsets, latency, renewals.
function Check.run(recording, options)
	options = options or {}

	local report = { failures = {}, n_failures = 0, watches = {} }

	local function fail(record)
		report.n_failures = report.n_failures + 1
		report.failures[#report.failures + 1] = record
	end

	if options.renewals then
		report.renewals = Check.renewals(assert(recording.renewals, "timer_check: --renewals without a renewals chunk"), fail,
			options)

		return report
	end

	assert(recording.header or recording.census, "timer_check: nothing to check; --renewals judges a renewals chunk")

	local header = recording.header

	if header then
		local t, n_frames = recording.t, header.frames
		local P, L = header.poll_interval or Ref.POLL, options.latency or 0
		local facts, f = {}, 0

		for s, record in ipairs(header.sources) do
			facts[s] = Ref.facts(template_of(record))
		end

		for k = 1, n_frames do
			f = math.max(f, recording.dt[k])
		end

		report.frames, report.polls, report.f = n_frames, #recording.polls, f
		report.stop_reason, report.settings_changed = header.stop_reason, header.settings_changed

		if header.settings_changed then
			fail({ kind = "settings", message = "a watched indicator's display mode changed during the section" })
		end

		local polls_by_w = {}

		for _, poll in ipairs(recording.polls) do
			polls_by_w[poll.w] = polls_by_w[poll.w] or {}
			polls_by_w[poll.w][#polls_by_w[poll.w] + 1] = poll
		end

		for _, list in pairs(polls_by_w) do
			sort_by_frame(list)
			hits_counted(list, facts, t)
		end

		local presence = presence_of(recording)
		local events = events_of(polls_by_w, #header.sources)
		local changes = {}

		for _, x in ipairs(recording.texts) do
			local key = x.w .. ":" .. x.e

			changes[key] = changes[key] or {}
			changes[key][#changes[key] + 1] = x
		end

		for _, list in pairs(changes) do
			sort_by_frame(list)
		end

		for w, watch in ipairs(header.watch) do
			local polls = polls_by_w[w] or {}
			local by_w = presence[w]
			local summary = { unit = watch.unit, bar = watch.bar or nil, breed = watch.breed, entries = {} }

			report.watches[w] = summary

			for e, entry in ipairs(header.entries) do
				local stats = { id = entry.id, time_mode = entry.time_mode, frames = 0, model = 0, model_failed = 0,
					engine_failed = 0, truth = 0, truth_failed = 0, zero = 0, blank_bad = 0, unknown_bad = 0, gone = 0,
					open = 0, unsettled = 0 }

				summary.entries[e] = stats

				if entry.time_mode then
					local expected, details = {}, {}

					for j, poll in ipairs(polls) do
						if poll.on[e] then
							expected[j], details[j] = evaluate(entry, poll, facts, t[poll.frame])

							if not same_value(poll.time[e], expected[j]) then
								stats.engine_failed = stats.engine_failed + 1
								fail({ kind = "engine", w = w, id = entry.id, frame = poll.frame, t = t[poll.frame],
									engine = poll.time[e], reference = expected[j] })
							end
						else
							expected[j] = NOT_ACTIVE
						end
					end

					local list, c, text, j = changes[w .. ":" .. e] or {}, 0, false, 0

					for k = 1, n_frames do
						while list[c + 1] and list[c + 1].frame <= k do
							c = c + 1
							text = list[c].text
						end

						while polls[j + 1] and polls[j + 1].frame <= k do
							j = j + 1
						end

						if text then
							stats.frames = stats.frames + 1
						end

						if j > 0 and (text or expected[j] ~= NOT_ACTIVE) then
							local value, engine = expected[j], polls[j].time[e]
							local ok = text == text_of(value) or polls[j].on[e] and same_value(engine, value) and
								text == Ref.text(engine)

							if not ok and j > 1 and t[k] < t[polls[j].frame] + P and text == text_of(expected[j - 1]) then
								ok = true
							end

							stats.model = stats.model + 1

							if not ok then
								stats.model_failed = stats.model_failed + 1
								fail({ kind = "model", w = w, id = entry.id, frame = k, t = t[k], shown = text,
									reference = text_of(value) })
							end
						end

						-- The truth check.
						local detail = j > 0 and details[j]

						if text and detail then
							local number, estimate = number_of(text)
							local peer = polls[j].peer

							if text == "0" or text == "~0" then
								stats.zero = stats.zero + 1
								fail({ kind = "zero", w = w, id = entry.id, frame = k, t = t[k], shown = text })
							elseif text == "" then
								if detail.timed and not (peer == "host" and detail.host_zero) then
									stats.blank_bad = stats.blank_bad + 1
									fail({ kind = "blank", w = w, id = entry.id, frame = k, t = t[k] })
								end
							elseif text == "?" then
								if peer == "host" and not detail.any_paused then
									stats.unknown_bad = stats.unknown_bad + 1
									fail({ kind = "unknown", w = w, id = entry.id, frame = k, t = t[k] })
								end
							elseif number and detail.source then
								local judged = entry.kind == "max" and entry.sources or { detail.source }
								local here = false

								for _, s in ipairs(judged) do
									here = here or there_at(by_w and by_w[s], k)
								end

								local removal = here and (entry.kind == "max" and all_gone_after(by_w, judged, k) or
									gone_after(by_w and by_w[detail.source], k))
								local settled = true

								if removal then
									for _, s in ipairs(judged) do
										if event_between(events[w] and events[w][s], polls[j].frame, removal) then
											settled = false
										end
									end
								end

								if not here then
									stats.gone = stats.gone + 1
								elseif not removal then
									stats.open = stats.open + 1
								elseif not settled or detail.any_paused then
									stats.unsettled = stats.unsettled + 1
								else
									local rest = t[removal] - t[k]
									local d = number - rest
									local low, high

									if estimate then
										low, high = Ref.client_bounds("drain", detail.total, f, detail.longest,
											detail.max_offset, L, 0, detail.slip)
									elseif peer == "host" then
										local o = options.offsets and detail.offset or 0

										if entry.kind == "max" then
											low, high = Ref.host_bounds("drain", detail.n, detail.j, f, detail.I)
										else
											low, high = Ref.host_bounds("window", detail.n, 0, f, detail.I, o)
										end
									else
										low, high = Ref.client_bounds("window", detail.n, f, detail.I,
											options.offsets and detail.offset or 0, L)
									end

									stats.truth = stats.truth + 1
									stats.low = math.min(stats.low or d, d)
									stats.high = math.max(stats.high or d, d)

									if not (d > low and d < high) then
										stats.truth_failed = stats.truth_failed + 1
										fail({ kind = "truth", w = w, id = entry.id, frame = k, t = t[k], shown = text,
											rest = rest, low = low, high = high })
									end
								end
							end
						end
					end
				end
			end
		end
	end

	if recording.census then
		report.shadow = Check.shadow(recording.census, options, fail, recording.renewals)
	end

	return report
end

-- The hits of a renewals log per enemy and source name, { t, hit }: noted in the frame of time t (hit
-- false: the state came or went, and its hits with it).
local function hits_of(renewals)
	local by_unit = {}

	for _, row in ipairs(renewals and renewals.rows or {}) do
		local by_name = by_unit[row.unit] or {}

		by_unit[row.unit] = by_name

		for s, source in ipairs(renewals.sources) do
			if row.s == s or row.s == 0 then
				local list = by_name[source.name] or {}
				local last = list[#list]

				by_name[source.name] = list

				if row.s == 0 or row.hit and not (last and last.hit == row.hit) then
					list[#list + 1] = { t = row.t, hit = row.hit }
				end
			end
		end
	end

	return by_unit
end

-- The census's shadow (see the header): per harness enemy and timed indicator, a client's copies built
-- from the stream of buff RPCs at no latency, the hits of the renewals log if there is one, the
-- reference client model at every poll interval from the first add to the server's last removal, and
-- its numbers against the server's removals.
function Check.shadow(census, options, fail, renewals)
	local P, f, L = census.poll_interval or Ref.POLL, census.longest_dt or 0, options.latency or 0
	local facts, templates = {}, {}
	local shadow = { checked = 0, failed = 0, after_silent = 0, unknown = 0, later = 0, entries = {} }

	for s, record in ipairs(census.sources) do
		templates[s] = record
		facts[s] = Ref.facts(template_of(record))
	end

	-- The events per enemy, in order.
	local by_unit, unit_hits = {}, hits_of(renewals)

	for _, event in ipairs(census.events) do
		by_unit[event.unit] = by_unit[event.unit] or {}
		by_unit[event.unit][#by_unit[event.unit] + 1] = event
	end

	for unit, events in pairs(by_unit) do
		for _, entry in ipairs(census.entries) do
			local in_entry = {}

			for _, s in ipairs(entry.sources) do
				in_entry[s] = true
			end

			-- The entry's events, and the times at which the server's stacks of all its sources are 0.
			local own, server, ends = {}, {}, {}

			for _, event in ipairs(events) do
				if in_entry[event.s] then
					own[#own + 1] = event

					if event.kind == 1 or event.kind == 2 then
						server[event.s] = event.stacks

						local any = false

						for s in pairs(in_entry) do
							any = any or (server[s] or 0) > 0
						end

						if not any then
							ends[#ends + 1] = event.t
						end
					end
				end
			end

			if #own > 0 then
				local stats = { id = entry.id, unit = unit, checked = 0, failed = 0, after_silent = 0, unknown = 0, later = 0 }
				-- Per source: the client's copy, the server's last renewal without an RPC, its last
				-- add_duration, and how many of the unit's hits have come; and the client's memory of them.
				local copies, silent_at, extended_at, n_hits, memory = {}, {}, {}, {}, Ref.memory()
				local i, tau = 1, own[1].t
				local last_end = ends[#ends] or own[#own].t

				-- The server's removal of a source's last stack after time x, and of the entry's.
				local function source_end(s, x)
					for _, event in ipairs(own) do
						if event.s == s and event.kind == 2 and event.stacks == 0 and event.t > x then
							return event.t
						end
					end

					return nil
				end

				local function entry_end(x)
					for _, t_end in ipairs(ends) do
						if t_end > x then
							return t_end
						end
					end

					return nil
				end

				-- Whether an add or a renewal of the entry's sources (any event but a removal) comes after
				-- time x and before the removal at y: it moves the end, so the number at x is not judged.
				local function renewed_between(x, y)
					for _, event in ipairs(own) do
						if event.kind ~= 2 and event.t > x + 1e-9 and event.t < y - 1e-9 then
							return true
						end
					end

					return false
				end

				while tau <= last_end + 1e-9 do
					while own[i] and own[i].t <= tau + 1e-9 do
						local event, s = own[i], own[i].s
						local template = templates[s]

						if event.kind == 1 then
							local copy = copies[s]

							if not copy or copy.stacks == 0 then
								copies[s] = { stacks = 1, start = event.t, multiplier = event.value or 1,
									next = facts[s].interval and event.t + facts[s].interval or nil }
							else
								copy.stacks = copy.stacks + 1

								if template.refresh_duration_on_stack or template.refresh_start_time_on_stack or
									template.refresh_duration_on_stacks_increased then
									copy.start = event.t
								end
							end
						elseif event.kind == 2 then
							local copy = copies[s]

							if copy then
								copy.stacks = math.max(copy.stacks - 1, 0)

								-- A drained stack goes in the server's tick (interval_buff.lua:30-48), and the copy's is about
								-- as late.
								if copy.next and templates[s].interval_stack_removal then
									copy.next = event.t + facts[s].interval
								end
							end
						elseif event.kind == 5 then
							extended_at[s] = event.t
						else
							silent_at[s] = event.t
						end

						i = i + 1
					end

					local sources, results = {}, {}
					local unseen, skew = false, 0

					for _, s in ipairs(entry.sources) do
						local copy = copies[s]

						if copy and copy.stacks > 0 then
							local duration = (templates[s].duration or 0) * copy.multiplier
							local progress = duration > 0 and math.max(0, math.min(1, (duration - (tau - copy.start)) / duration)) or 0
							local name = templates[s].name
							local list, h = unit_hits[unit] and unit_hits[unit][name], n_hits[s] or 0

							-- The copy's own ticks, between two removals without drift.
							while copy.next and copy.next < tau - 1e-9 do
								copy.next = copy.next + facts[s].interval
							end

							memory[name] = memory[name] or { stacks = 0 }

							while list and list[h + 1] and list[h + 1].t <= tau + 1e-9 do
								h = h + 1
								memory[name].hit = list[h].hit or nil
							end

							n_hits[s] = h

							local reading = { stacks = copy.stacks, progress = progress, duration = duration, paused = false,
								start = copy.start, next = copy.next, now = tau }

							Ref.observe(memory, facts[s], reading)

							local hit = reading.hit

							sources[#sources + 1] = { facts[s], reading }
							results[#results + 1] = { s, facts[s], reading, Ref.source(facts[s], reading, "client", false) }

							-- A renewal without an RPC that no hit since stands for.
							local silent = silent_at[s]

							if silent and silent >= copy.start then
								if not hit or hit < silent - Check.late(name) then
									unseen = true
								elseif hit <= silent + Check.MATCH then
									skew = math.max(skew, math.abs(hit - silent))
								end
							end

							if extended_at[s] and extended_at[s] >= copy.start then
								unseen = true
							end
						end
					end

					if #sources > 0 then
						local class, seconds = Ref.entry(entry.kind, sources, "client", false)

						if class == Ref.UNKNOWN then
							stats.unknown = stats.unknown + 1
						elseif class ~= Ref.NONE then
							local shown = math.ceil(seconds)
							local removal

							if entry.kind == "max" then
								removal = entry_end(tau)
							else
								local best = counted("min", class, results)

								removal = best and source_end(best[1], tau)
							end

							if removal and renewed_between(tau, removal) then
								stats.later = stats.later + 1
								removal = nil
							end

							if removal then
								local total, longest, offset, slip = 0, 0, 0, 0

								for _, source in ipairs(sources) do
									total = total + source[2].stacks
									longest = math.max(longest, source[1].interval or 0)
									offset = math.max(offset, source[1].offset)
									slip = math.max(slip, Ref.slip(source[1], source[2]))
								end

								local low, high = Ref.client_bounds(class == Ref.EXACT and "window" or "drain", total, f,
									longest, offset, L + skew, 0, slip)
								local d = shown - (removal - tau)

								stats.checked = stats.checked + 1

								if not (d > low and d < high) then
									if unseen then
										stats.after_silent = stats.after_silent + 1
									else
										stats.failed = stats.failed + 1
										fail({ kind = "shadow", unit = unit, id = entry.id, t = tau, shown = shown,
											rest = removal - tau, low = low, high = high })
									end
								end
							end
						end
					end

					tau = tau + P
				end

				shadow.checked = shadow.checked + stats.checked
				shadow.failed = shadow.failed + stats.failed
				shadow.after_silent = shadow.after_silent + stats.after_silent
				shadow.unknown = shadow.unknown + stats.unknown
				shadow.later = shadow.later + stats.later
				shadow.entries[#shadow.entries + 1] = stats
			end
		end
	end

	table.sort(shadow.entries, function(a, b)
		return a.unit < b.unit or a.unit == b.unit and a.id < b.id
	end)

	return shadow
end

-- What a source's counts say, for the coordinator to read at once: the verdict and whether it failed.
-- `K` its silent point, `problems` what the judge could not excuse.
local function verdict_of(total, K, problems)
	local parts = {}

	local function part(n, of, text)
		if n > 0 then
			parts[#parts + 1] = string.format("%d of %d %s (%.1f %%)", n, of, text, 100 * n / of)
		end
	end

	part(total.missed, total.renewals, "renewals missed")
	part(total.wrong, total.hits, "hits false")
	part(total.near, total.hits, "hits beside a start")
	part(total.above, total.hits, "hits above the maximum")

	local list = table.concat(parts, ", ")

	if problems > 0 then
		return "FAILED: " .. list, true
	elseif total.matched > 0 then
		return #parts > 0 and string.format("ok, with expected misses: %s; %d matched", list, total.matched) or
			string.format("ok: %d renewals matched, no false hit", total.matched), false
	elseif total.hits > 0 and total.below_hits == total.hits then
		return string.format("not tested: all %d hits below K (%d stacks)", total.hits, K), false
	end

	if total.above > 0 then
		return "not tested: a critical hit stepped over the flamer's maximum, repeat the scene; " .. list, false
	end

	return "not tested: no renewal at K (" .. K .. (K == 1 and " stack)" or " stacks)") ..
		(#parts > 0 and "; " .. list or ""), false
end

-- The judge of the renewals log (see the header). Returns { result, entries, sources, unseen, expected }:
-- the counts per enemy and source with a row, and per source over all enemies, with its verdict; the
-- sources without a row; and what counted but is no failure. A failure per missed renewal ("missed": t
-- the frame it was seen in, start the new start, hit the nearest hit, if any) and per false hit
-- ("false": t the frame it was noted in, hit its time, start the one in force) that the source's known
-- limits and options.expect_missed or expect_false do not cover, and one when rows were lost.
function Check.renewals(log, fail, options)
	local out = { rows = log.n_rows, lost = log.lost, stop_reason = log.stop_reason or nil, entries = {}, sources = {},
		unseen = {}, expected = {} }
	local spans, open, by_key, failed, tested = {}, {}, {}, {}, false
	local eps = 1e-9

	-- What was seen of an enemy without a gap: { unit, from, to, [source] = its rows }.
	for _, row in ipairs(log.rows) do
		local span = open[row.unit]

		if row.s == 0 then
			if span then
				span.to = row.t
			end

			span = row.stacks == 1 and { unit = row.unit, from = row.t } or nil
			open[row.unit] = span
			spans[#spans + 1] = span
		else
			span[row.s] = span[row.s] or {}
			span[row.s][#span[row.s] + 1] = row
		end
	end

	local function new_stats(id, unit)
		return { id = id, unit = unit, renewals = 0, matched = 0, waited = 0, missed = 0, below = 0, hits = 0,
			wrong = 0, near = 0, above = 0, below_hits = 0, idle = 0, open = 0 }
	end

	for s, record in ipairs(log.sources) do
		local name, K = record.name, Ref.facts(template_of(record)).silent
		local late, total, seen = Check.late(name), new_stats(record.name), false
		local flame = Check.FLAMES[name]
		-- How far a start may be from a hit that is not false.
		local near = flame and Check.FLAME_NEAR or late
		-- Missed renewals, false hits, the most stacks a matched renewal came at, and the most of all.
		local missed, wrong, maximum, highest = {}, {}, 0, 0

		out.sources[s] = total

		-- Whether the hit at `hit` can be the one behind the start `start`.
		local function matches(start, hit)
			return start - hit <= late + eps and hit - start <= Check.MATCH + eps
		end

		local function count(stats, key)
			stats[key], total[key] = stats[key] + 1, total[key] + 1
		end

		for _, span in ipairs(spans) do
			local rows = span[s] or {}
			local to = span.to or log.ended_t or log.rows[#log.rows].t
			local key = span.unit .. ":" .. s
			local stats = by_key[key]
			-- The hits, in order: { row = the row that noted it, last = the index of its last row }.
			local hits = {}

			if not stats and #rows > 0 then
				stats, seen = new_stats(name, span.unit), true
				by_key[key] = stats
				out.entries[#out.entries + 1] = stats
			end

			for i, row in ipairs(rows) do
				local current = hits[#hits]

				if row.hit and current and current.last == i - 1 and current.row.hit == row.hit then
					current.last = i
				elseif row.hit then
					hits[#hits + 1] = { row = row, first = i, last = i }
				end
			end

			local stacks, start = 0, false
			-- Until when the last removal keeps a client's hits from counting.
			local quiet = -math.huge

			for _, row in ipairs(rows) do
				highest = math.max(highest, row.stacks)

				if row.stacks < stacks then
					quiet = row.t + (record.interval or 0) + Ref.REMOVAL_SLACK
				elseif row.stacks > stacks then
					quiet = -math.huge
				end

				-- What the enemy started with is a stack gained here.
				if row.start and row.start ~= start and row.stacks <= stacks then
					local nearest, matched, waited = nil, false, true

					for _, hit in ipairs(hits) do
						local noted = hit.row

						if matches(row.start, noted.hit) then
							matched = true
							waited = waited and noted.t < quiet
						end

						if not nearest or math.abs(noted.hit - row.start) < math.abs(nearest - row.start) then
							nearest = noted.hit
						end
					end

					count(stats, "renewals")

					if row.stacks >= K and matched then
						count(stats, "matched")
						maximum = math.max(maximum, row.stacks)

						if waited then
							count(stats, "waited")
						end
					elseif row.stacks >= K and to < row.t + Check.MATCH then
						count(stats, "open")
					else
						count(stats, "missed")

						if row.stacks < K then
							count(stats, "below")
						end

						missed[#missed + 1] = { kind = "missed", unit = span.unit, id = name, t = row.t, start = row.start,
							hit = nearest, stacks = row.stacks, K = K }
					end
				end

				stacks, start = row.stacks, row.start
			end

			for _, hit in ipairs(hits) do
				local row, counted, at_K = hit.row, nil, false

				-- The first row whose window a poll had counted from it.
				for i = hit.first, hit.last do
					local other = rows[i]

					at_K = at_K or other.stacks >= K

					if not counted and other.counted and other.stacks >= K and other.start and row.hit > other.start then
						counted = other
					end
				end

				if row.t > span.from then
					local renewed, beside = false, false

					-- By a renewal or a stack gained.
					for _, other in ipairs(rows) do
						if other.start then
							renewed = renewed or matches(other.start, row.hit)
							beside = beside or flame and math.abs(other.start - row.hit) <= near + eps
						end
					end

					count(stats, "hits")

					if row.stacks < K and not counted then
						-- Not read: the model counts from the copy's start.
						count(stats, "below_hits")
					elseif not renewed and not beside and to < row.hit + near then
						count(stats, "open")
					elseif not renewed and counted then
						wrong[#wrong + 1] = { stats = stats, beside = beside, kind = "false", unit = span.unit, id = name,
							t = row.t, hit = row.hit, start = counted.start, stacks = counted.stacks, K = K }
					elseif not renewed then
						count(stats, "idle")
					end
				end
			end
		end

		-- What the rules can't avoid (see the header).
		local problems = 0
		local missed_ok = options.expect_missed or flame and total.missed < Check.MISSED_SHARE * total.renewals

		local function judge(record, excused)
			record.stats, record.beside = nil, nil

			if excused then
				out.expected[#out.expected + 1] = record
			else
				problems = problems + 1
				fail(record)
			end
		end

		for _, record in ipairs(missed) do
			judge(record, missed_ok and total.matched > 0 and record.stacks >= K)
		end

		for _, record in ipairs(wrong) do
			local above = flame and record.stacks <= Check.FLAME_MAXIMUM and
				(maximum > 0 and record.stacks == maximum + 1 or
				maximum == 0 and record.stacks == highest and highest >= Check.FLAME_ABOVE)
			local excused = record.beside and "near" or above and "above"

			count(record.stats, excused or "wrong")
			judge(record, excused or options.expect_false)
		end

		if seen then
			local bad

			total.verdict, bad = verdict_of(total, K, problems)
			failed[#failed + 1] = bad and name or nil
			tested = tested or total.matched > 0
		else
			out.unseen[#out.unseen + 1] = name
		end
	end

	table.sort(out.entries, function(a, b)
		return a.unit < b.unit or a.unit == b.unit and a.id < b.id
	end)

	if (log.lost or 0) > 0 then
		fail({ kind = "rows", message = log.lost .. " rows more than the log holds: nothing after them is judged",
			t = log.ended_t or nil })
		failed[#failed + 1] = "rows lost"
	end

	out.result = #failed > 0 and "FAILED (" .. table.concat(failed, ", ") .. ")" or tested and "ok" or "nothing tested"

	return out
end

-- The printed report: a line per watch and indicator, the shadow's, the renewals log's per source and
-- enemy, and the first `show` failures.
function Check.lines(report, show)
	local lines = {}

	local function add(...)
		lines[#lines + 1] = string.format(...)
	end

	if report.frames then
		add("section: %d frames, %d polls, longest frame %.4f s%s", report.frames, report.polls, report.f,
			report.stop_reason and ", stopped: " .. tostring(report.stop_reason) or "")

		for w, watch in ipairs(report.watches) do
			add("watch %d: %s%s (%s)", w, watch.bar and "boss bar " .. watch.bar .. ", " or "", "enemy " .. tostring(watch.unit),
				tostring(watch.breed))

			for _, s in ipairs(watch.entries) do
				if s.time_mode then
					add("  %-20s frames %d, model %d (%d failed, engine %d), truth %d (%d failed; shown - rest %s to %s), " ..
						"0: %d, bad \"\": %d, bad \"?\": %d, not judged: %d unsettled, %d gone, %d open", s.id, s.frames, s.model,
						s.model_failed, s.engine_failed, s.truth, s.truth_failed, s.low and string.format("%.3f", s.low) or "-",
						s.high and string.format("%.3f", s.high) or "-", s.zero, s.blank_bad, s.unknown_bad, s.unsettled, s.gone,
						s.open)
				end
			end
		end
	end

	local shadow = report.shadow

	if shadow then
		add("shadow: %d checked, %d failed, %d after a renewal the stream does not show, %d unknown, %d renewed later",
			shadow.checked, shadow.failed, shadow.after_silent, shadow.unknown, shadow.later)

		for _, s in ipairs(shadow.entries) do
			add("  enemy %d %-20s checked %d, failed %d, after a silent renewal %d, unknown %d, renewed later %d", s.unit,
				s.id, s.checked, s.failed, s.after_silent, s.unknown, s.later)
		end
	end

	local renewals = report.renewals

	if renewals then
		add("result: %s", renewals.result)

		for _, total in ipairs(renewals.sources) do
			if total.verdict then
				add("  %s: %s", total.id, total.verdict)
			end
		end

		if #renewals.unseen > 0 then
			add("  not seen: %s", table.concat(renewals.unseen, ", "))
		end

		add("renewals: %d rows, %d lost%s", renewals.rows, renewals.lost,
			renewals.stop_reason and ", stopped: " .. tostring(renewals.stop_reason) or "")

		local function counts(s)
			return string.format("silent renewals %d: matched %d, missed %d (%d below K); hits %d: false %d, below K %d, " ..
				"beside a start %d, above the maximum %d, moved nothing %d; matched in the wait %d, left open %d", s.renewals,
				s.matched, s.missed, s.below, s.hits, s.wrong, s.below_hits, s.near, s.above, s.idle, s.waited, s.open)
		end

		for _, total in ipairs(renewals.sources) do
			if total.verdict then
				add("source %s: %s", total.id, counts(total))
			end

			for _, s in ipairs(renewals.entries) do
				if s.id == total.id then
					add("  enemy %d: %s", s.unit, counts(s))
				end
			end
		end
	end

	local function list(title, records)
		add("%s: %d", title, #records)

		for i = 1, math.min(show or 20, #records) do
			local failure = records[i]
			local parts = {}

			for _, key in ipairs({ "kind", "message", "w", "unit", "id", "frame", "t", "shown", "reference", "engine",
				"rest", "low", "high", "hit", "start", "stacks", "K" }) do
				local value = failure[key]
				-- Gameplay times keep their milliseconds however long the session.
				local form = (key == "t" or key == "hit" or key == "start") and "%.3f" or "%.6g"

				if value ~= nil then
					parts[#parts + 1] = key .. "=" .. (type(value) == "number" and string.format(form, value) or tostring(value))
				end
			end

			add("  %s", table.concat(parts, " "))
		end
	end

	list("failures", report.failures)

	if renewals and #renewals.expected > 0 then
		list("expected, no failures", renewals.expected)
	end

	return lines
end

if arg and arg[0] and arg[0]:match("timer_check%.lua$") then
	local paths, options, show = {}, {}, 20

	for _, a in ipairs(arg) do
		if a == "--offsets" then
			options.offsets = true
		elseif a == "--renewals" then
			options.renewals = true
		elseif a == "--expect=missed" or a == "--expect=false" or a == "--expect=missed,false" then
			options.expect_missed = a:find("missed", 1, true) ~= nil
			options.expect_false = a:find("false", 1, true) ~= nil
		elseif a:match("^%-%-latency=") then
			options.latency = tonumber(a:match("=(.*)$"))
		elseif a:match("^%-%-show=") then
			show = tonumber(a:match("=(.*)$"))
		elseif a:match("^%-%-") then
			io.stderr:write("timer_check: unknown option " .. a .. "\n")
			os.exit(2)
		else
			paths[#paths + 1] = a
		end
	end

	if #paths == 0 then
		io.stderr:write("usage: luajit tests/Healthbars/tools/timer_check.lua [--offsets] [--latency=L] " ..
			"[--renewals [--expect=missed,false]] [--show=N] <file> ...\n")
		os.exit(2)
	end

	local report = Check.run(Check.load_files(paths), options)

	for _, line in ipairs(Check.lines(report, show)) do
		print(line)
	end

	os.exit(report.n_failures > 0 and 1 or 0)
end

return Check
