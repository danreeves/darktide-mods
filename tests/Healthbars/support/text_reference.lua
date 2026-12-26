-- The sizes, colours, animation and limit of the texts (increment 18b), computed a second way for test_texts.lua:
-- from the design's rules alone, in pixels, with an array of numbers for each enemy, the oldest first. Nothing here
-- reads the mod.
--
-- A text's font follows the resolution scale RS and its place the HUD scale P. What a size s above 1 adds to a
-- distance is as large in pixels as what it adds to the letters, so it follows RS; a size below 1 takes the distance
-- a text of that size had at a HUD scale of 100 %, never more than today's.

local Reference = {}

Reference.NORMAL, Reference.WEAKSPOT, Reference.CRITICAL, Reference.REPORT, Reference.LABEL = 1, 2, 3, 4, 5

local NORMAL, WEAKSPOT, CRITICAL, REPORT, LABEL = 1, 2, 3, 4, 5
local KINDS = { "damage_number_normal", "damage_number_weakspot", "damage_number_critical", "dps_report", "info_label" }

-- The setting ids by kind: KINDS[k] .. "_size" and .. "_color".
Reference.KINDS = KINDS

-- Today's colours, ARGB.
local TODAY = { { 255, 255, 255, 255 }, { 255, 255, 255, 0 }, { 255, 255, 165, 0 }, { 255, 255, 255, 255 },
	{ 255, 255, 255, 255 } }

Reference.TODAY = TODAY

-- Measured in recordings of the game (Proxima Nova Bold, 2026-12-19): where a digit or capital begins and ends below
-- the text's place, and how wide a digit is, as shares of the font size.
Reference.CAPS_TOP = 0.23
Reference.FOOT = 0.945
Reference.DIGIT = 0.557

-- The distance in pixels that is `units` for a text of size 1, for one of size s.
local function distance(units, s, P, RS)
	if s == 1 then
		return units * P
	elseif s > 1 then
		return units * P + units * (s - 1) * RS
	end

	return math.min(units * P, units * s * RS)
end

Reference.distance = distance

-- What the settings say, at their defaults where one is missing: sizes (shares) and colors by kind, pop (the pixels
-- added at the start, for a size of 1) and limit.
function Reference.read(settings, RS)
	local r = { sizes = {}, colors = {} }

	for k = 1, 5 do
		r.colors[k] = settings[KINDS[k] .. "_color"] or TODAY[k]
		-- A fully transparent kind is not there, so it asks for no more room than the smallest size.
		r.sizes[k] = r.colors[k][1] == 0 and 0.5 or (settings[KINDS[k] .. "_size"] or 100) / 100
	end

	local animation = settings.damage_number_animation or "full"

	r.pop = ({ full = 30, small = 10 * RS, off = 0 })[animation]
	r.limit = tonumber(settings.damage_number_limit) or math.huge

	return r
end

-- The distances of a screen with these settings, in pixels. `below`: damage numbers can stand above the report.
function Reference.places(settings, P, RS, below)
	local s = Reference.read(settings, RS).sizes
	local plain = math.max(s[NORMAL], s[WEAKSPOT])
	local step = distance(38, plain, P, RS)
	-- What the label's letters grow, they grow upwards: 13.5 units at size 1.
	local rise = distance(13.5, s[LABEL], P, RS) - 13.5 * P

	return {
		step = { step, step, distance(38, s[CRITICAL], P, RS) },
		-- The newest number is 1.5 times its size when critical and 1.2 times when not.
		report = below and distance(24, math.max(s[CRITICAL], plain * 1.2 / 1.5), P, RS) or 24 * P,
		label = -34 * P - rise,
		rise = rise,
		box = 600 * math.max(1, s[1], s[2], s[3], s[4], s[5]) * P,
	}
end

-- ---------------------------------------------------------------------------
-- One enemy's damage numbers
-- ---------------------------------------------------------------------------

local Numbers = {}

Numbers.__index = Numbers

function Reference.new_numbers()
	return setmetatable({ list = {}, own_number_next = false }, Numbers)
end

-- A hit. One of a fully transparent kind is not there at all. A hit less than 0.2 s after the last one of the newest
-- number goes into it, unless either is critical.
function Numbers:hit(settings, t, value, weakspot, critical, max_health)
	local r = Reference.read(settings, 1)
	local kind = critical and CRITICAL or weakspot and WEAKSPOT or NORMAL
	local list = self.list

	if r.colors[kind][1] == 0 then
		return
	end

	local newest = list[#list]

	if critical or self.own_number_next or not newest or t - newest.start >= 0.2 then
		list[#list + 1] = { value = value, kind = kind, start = t, age = 0, grown = 0, growing = true, settled = false }
		self.own_number_next = critical

		while #list > r.limit do
			table.remove(list, 1)
		end
	else
		newest.value = math.min(newest.value + value, max_health or math.huge)
		newest.kind, newest.start, newest.age = kind, t, 0
	end
end

-- The next frame: the texts it draws, the newest first, each { text, font, color (ARGB, before the healthbar's own
-- alpha), dx, dy (pixels from the healthbar's place), layer (above the healthbar's texts) }.
function Numbers:frame(settings, dt, P, RS)
	local r = Reference.read(settings, RS)
	local places = Reference.places(settings, P, RS)
	local list, calls, stay = self.list, {}, {}
	local fade, dx = 1, 0

	for i = #list, 1, -1 do
		local n = list[i]
		local s = r.sizes[n.kind]
		local font = (n.value > 99 and 14.4 or 17) * s * RS
		local gone = n.age >= 3

		if not gone then
			n.age = n.age + dt
			table.insert(stay, 1, n)
		end

		if n.growing or n.kind == CRITICAL then
			if n.grown < 0.2 then
				-- A number larger than today's doesn't start larger still.
				font = font + r.pop * math.min(s, 1) * (1 - n.grown / 0.2)
				n.grown = n.grown + dt
			else
				n.growing, n.settled = false, true
			end
		elseif n.settled and n.age > 2 then
			-- The last second: this number shrinks, and it and all older ones fade.
			font = font * (3 - n.age)
			fade = fade * (3 - n.age)
		end

		if i == #list then
			font = font * (n.kind == CRITICAL and 1.5 or 1.2)
		end

		local c = r.colors[n.kind]

		calls[#calls + 1] = { text = n.value, font = font, color = { c[1] * fade, c[2], c[3], c[4] }, dx = dx, dy = 0,
			layer = #list - i }
		dx = dx + places.step[n.kind]
	end

	self.list = stay

	return calls
end

-- All texts of one healthbar in the next frame, in the order in which they are drawn: numbers (or false), report,
-- label (texts or false).
function Reference.texts(settings, numbers, report, label, dt, P, RS, below)
	local r = Reference.read(settings, RS)
	local places = Reference.places(settings, P, RS, below)
	local calls = numbers and numbers:frame(settings, dt, P, RS) or {}

	if report then
		calls[#calls + 1] = { text = report, font = 14.4 * r.sizes[REPORT] * RS, color = r.colors[REPORT], dx = 0,
			dy = places.report, layer = 0 }
	end

	if label then
		calls[#calls + 1] = { text = label, font = 14.4 * r.sizes[LABEL] * RS, color = r.colors[LABEL], dx = 0,
			dy = places.label, layer = 0 }
	end

	return calls, places
end

return Reference
