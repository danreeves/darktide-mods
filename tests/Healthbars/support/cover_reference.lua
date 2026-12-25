-- The rules of Fade healthbars behind other enemies (#192), written a second time and in another way than
-- HealthbarsCover.lua, for test_cover.lua: which bodies stand on the screen, how much of each the nearer ones
-- cover, and what every healthbar's fade is after each frame.
--
-- The cover here keeps nothing from one body to the next: for every column of the screen whose middle a body stands
-- over, all the others are gone through again. Ref.cover is the rule: one stretch of each column counts as covered.
-- Two truths are there to hold it against. Ref.union is what the nearer bodies cover of the same columns, all of them
-- put together (and Ref.sampled the same by samples up and down): it shows what the one stretch leaves out.
-- Ref.hidden knows no columns: it looks from the camera at the body as it stands in the world, sampled across it, and
-- shows what the columns make of narrow bodies. Ref.watched is the rule of the version the maintainer watched, with
-- wider columns, each of which a body covers as soon as it touches it, and everything below the highest nearer body.
--
-- A crowd is an array of bodies { unit, breed, x, y, z } (the feet, in metres) and a view { x, y, z, yaw, pitch,
-- fov, width, height }: the camera's place, its turn from +y towards -x and upwards, the vertical angle of view and
-- the screen in pixels.

local Ref = {}

local floor, max, min = math.floor, math.max, math.min

Ref.LOOK = 0.2
Ref.ENTER = 0.75
Ref.LEAVE = 0.4
Ref.LOOKS = 3
Ref.FADE = 0.3
Ref.OWN_HIT = 3

-- Metres: the mean height of the breed, and half the width: 15 % of the breed's height, 19 % for Ogryns and
-- monsters.
function Ref.size(breed)
	local base, range, tags = breed.base_height or 1.9, breed.size_variation_range, breed.tags
	local mean = range and (range[1] + range[2]) / 2 or 1

	return base * mean, base * (tags and (tags.ogryn or tags.monster) and 0.19 or 0.15)
end

-- The screen's width where its height is 1080, at most 3840 of it.
function Ref.width(view)
	return min(1080 * view.width / view.height, 3840)
end

-- The bodies of the crowd between 0.4 and 25.9 m deep, whether they are on the screen or beside it. Each has its
-- edges on a screen `width` wide (y downwards) and its depth in quarters of a metre. They come in the order in which
-- they count: from the nearest quarter to the farthest, and within one the last in the side's list first.
local function project(crowd, view, width)
	local middle = 1080 / 2
	local pixels = middle / math.tan(view.fov / 2)
	local out = {}

	for i = 1, #crowd do
		local body = crowd[i]
		local east, north, over = body.x - view.x, body.y - view.y, body.z - view.z
		-- Turned back by the yaw, then by the pitch.
		local across = east * math.cos(view.yaw) + north * math.sin(view.yaw)
		local ahead = north * math.cos(view.yaw) - east * math.sin(view.yaw)
		local depth = ahead * math.cos(view.pitch) + over * math.sin(view.pitch)
		local above = over * math.cos(view.pitch) - ahead * math.sin(view.pitch)

		if depth > 0.4 and depth < 25.9 then
			local height, half = Ref.size(body.breed)
			local x = width / 2 + pixels * across / depth
			local foot = middle - pixels * above / depth

			out[#out + 1] = { unit = body.unit, breed = body.breed, left = x - pixels * half / depth,
				right = x + pixels * half / depth, foot = foot, top = foot - pixels * height / depth, depth = depth,
				quarter = floor(depth * 4), place = i }
		end
	end

	table.sort(out, function(a, b)
		return a.quarter < b.quarter or a.quarter == b.quarter and a.place > b.place
	end)

	return out
end

-- Whether body `b` stands over the middle of the screen's column k: they are 4 units wide, the first one is 0.
local function stands_over(b, k)
	local middle = 4 * k + 2

	return b.left < middle and b.right >= middle
end

-- The bodies that count, each with the columns it stands over (`columns`). One that stands over none, beside the
-- screen or between two middles, does not count, nor what can't be targeted.
function Ref.bodies(crowd, view)
	local width = Ref.width(view)
	local last = math.ceil(width / 4) - 1
	local out = {}

	for _, b in ipairs(project(crowd, view, width)) do
		b.columns = {}

		for k = max(floor(b.left / 4) - 1, 0), min(floor(b.right / 4) + 1, last) do
			if stands_over(b, k) then
				b.columns[#b.columns + 1] = k
			end
		end

		if #b.columns > 0 and not b.breed.is_untargetable then
			out[#out + 1] = b
		end
	end

	return out
end

-- Whether `other` stands before `b`: at least one whole quarter of a metre lies between theirs.
local function before(other, b)
	return other.quarter < b.quarter - 1
end

-- The share of body `b` that `length_in(k)` covers, over the columns it stands over. length_in gives the covered
-- length of b in column k.
local function share(b, length_in)
	local covered = 0

	for _, k in ipairs(b.columns) do
		covered = covered + length_in(k)
	end

	return covered / (#b.columns * (b.foot - b.top))
end

-- What the stretch from `top` to `foot` has in common with body b.
local function common(b, top, foot)
	return max(min(b.foot, foot) - max(b.top, top), 0)
end

-- How much of the stretch from `top` to `foot` (downwards) all the `parts` ({ top, foot }) cover together: from the
-- highest to the lowest, each from where the ones above it end.
local function together(parts, top, foot)
	table.sort(parts, function(a, b)
		return a[1] < b[1]
	end)

	local length, reached = 0, top

	for _, part in ipairs(parts) do
		local from, to = max(part[1], reached), min(part[2], foot)

		if to > from then
			length = length + to - from
			reached = to
		end
	end

	return length
end

-- The rule. In each column one stretch is covered: the first nearer body's to begin with. A body that has a point in
-- common with it makes it longer, up to that body's ends. One that has none takes its place.
function Ref.cover(bodies, b)
	return share(b, function(k)
		local top, foot

		for _, other in ipairs(bodies) do
			if before(other, b) and stands_over(other, k) then
				if top and max(top, other.top) <= min(foot, other.foot) then
					top, foot = min(top, other.top), max(foot, other.foot)
				else
					top, foot = other.top, other.foot
				end
			end
		end

		return top and common(b, top, foot) or 0
	end)
end

-- What the nearer bodies cover of b's columns, all of them.
function Ref.union(bodies, b)
	return share(b, function(k)
		local parts = {}

		for _, other in ipairs(bodies) do
			if before(other, b) and stands_over(other, k) then
				parts[#parts + 1] = { other.top, other.foot }
			end
		end

		return together(parts, b.top, b.foot)
	end)
end

-- Ref.union by `n` samples in every column.
function Ref.sampled(bodies, b, n)
	return share(b, function(k)
		local hits = 0

		for i = 1, n do
			local y = b.top + (i - 0.5) / n * (b.foot - b.top)

			for _, other in ipairs(bodies) do
				if before(other, b) and stands_over(other, k) and other.top <= y and other.foot >= y then
					hits = hits + 1

					break
				end
			end
		end

		return hits / n * (b.foot - b.top)
	end)
end

-- What of the i-th body of the crowd the nearer ones hide from the camera, without columns or depth buckets. Every
-- body is an upright rectangle in the world, turned to the camera. `n` lines up and down body i, side by side: of each
-- the part whose rays to the camera go through another one's rectangle. A body nearer by any distance counts, unless
-- it can't be targeted. Lines beside the screen are left out; nil if all of them are.
function Ref.hidden(crowd, view, i, n)
	local body = crowd[i]
	local height, half = Ref.size(body.breed)
	local east, north = body.x - view.x, body.y - view.y
	local distance = math.sqrt(east ^ 2 + north ^ 2)
	local foot, head = body.z - view.z, body.z - view.z + height
	local others = {}

	for j, other in ipairs(crowd) do
		local x, y = other.x - view.x, other.y - view.y
		local d = math.sqrt(x ^ 2 + y ^ 2)

		if j ~= i and d < distance and not other.breed.is_untargetable then
			local other_height, other_half = Ref.size(other.breed)

			others[#others + 1] = { x = x / d, y = y / d, d = d, half = other_half, foot = other.z - view.z,
				head = other.z - view.z + other_height }
		end
	end

	local width = Ref.width(view)
	local pixels = 540 / math.tan(view.fov / 2)
	local covered, lines = 0, 0

	for line = 1, n do
		local aside = ((line - 0.5) / n * 2 - 1) * half
		-- The line's place on the ground, seen from the camera.
		local x, y = east + north / distance * aside, north - east / distance * aside
		local across, ahead = x * math.cos(view.yaw) + y * math.sin(view.yaw), y * math.cos(view.yaw) - x * math.sin(view.yaw)
		local on_screen = pixels * across / (ahead * math.cos(view.pitch) + foot * math.sin(view.pitch))

		if ahead > 0 and math.abs(on_screen) <= width / 2 then
			local parts = {}

			for _, other in ipairs(others) do
				-- Its rays meet the other one's plane at this share of their way.
				local way = other.d / (x * other.x + y * other.y)

				if way > 0 and way < 1 and math.abs(x * other.y - y * other.x) * way < other.half then
					parts[#parts + 1] = { -other.head / way, -other.foot / way }
				end
			end

			lines = lines + 1
			covered = covered + together(parts, -head, -foot)
		end
	end

	return lines > 0 and covered / (lines * height) or nil
end

-- The covers of a crowd by unit, as the version the maintainer watched worked them out (LuaExec, 2026-12-25): on a
-- screen 1920 units wide in columns of 8, of which a body has every one it touches, and in each of them all below the
-- highest nearer body is covered. What can't be targeted counts too.
function Ref.watched(crowd, view)
	local bodies, out = project(crowd, view, 1920), {}

	for _, b in ipairs(bodies) do
		if b.right > 0 and b.left < 1920 then
			local first, last = max(floor(b.left / 8), 0), min(floor(b.right / 8), 239)
			local covered = 0

			for k = first, last do
				local highest = b.foot

				for _, other in ipairs(bodies) do
					if before(other, b) and floor(other.left / 8) <= k and floor(other.right / 8) >= k then
						highest = min(highest, other.top)
					end
				end

				covered = covered + common(b, highest, b.foot)
			end

			out[b.unit] = covered / ((last - first + 1) * (b.foot - b.top))
		end
	end

	return out
end

-- The covers of a crowd by unit, by Ref.cover or Ref.union (Ref.cover without one), nil for a body that does not
-- count.
function Ref.covers(crowd, view, rule)
	local bodies, out = Ref.bodies(crowd, view), {}

	for _, b in ipairs(bodies) do
		out[b.unit] = (rule or Ref.cover)(bodies, b)
	end

	return out, bodies
end

-- ---------------------------------------------------------------------------
-- What each healthbar's fade is, for a world of support/runtime_world.lua
-- ---------------------------------------------------------------------------

-- The world's camera and living enemies as a view and a crowd.
function Ref.of_world(w)
	local camera, resolution = w.camera, w.natives.resolution
	local forward = camera.rotation.forward
	local crowd = {}

	for _, unit in ipairs(w.enemies) do
		local extensions = w.env.units[unit]

		if w.G.HEALTH_ALIVE[unit] and w.G.ALIVE[unit] and extensions and
			(extensions.unit_data_system or w.st.by_unit[unit]) then
			local p = w.positions[unit]

			crowd[#crowd + 1] = { unit = unit, breed = w.units[unit].breed, x = p[1], y = p[2], z = p[3] }
		end
	end

	return crowd, { x = camera.pos[1], y = camera.pos[2], z = camera.pos[3], yaw = math.atan2(-forward[1], forward[2]),
		pitch = math.asin(forward[3]), fov = camera.fov, width = resolution.width, height = resolution.height }
end

local Model = {}

Model.__index = Model

-- A model of the fades of a world. Call before_frame before each frame and after_frame after it; hit for every hit
-- by the local player's own melee or ranged weapon, in the frame before it is read.
function Ref.model(w)
	return setmetatable({ w = w, state = {}, look = 0, next_look = 0, last_t = -10, hits = {}, looks = 0, even = 0, gaps = 0,
		alone = 0 }, Model)
end

function Model:hit(unit)
	self.hits[#self.hits + 1] = unit
end

-- The enemies' entries as they are before the frame, and what of them was on the screen in the last one.
function Model:before_frame()
	local entries = {}

	for unit, e in pairs(self.w.st.by_unit) do
		entries[unit] = { e = e, gen = e.gen, in_view = e.in_view, shown = e.vis > 0 and e.in_view }
	end

	self.entries = entries
end

-- The state of an entry's enemy: faded, how far (p), looks in a row, the last look that saw it (false: the last one
-- did not), the last own hit.
local function state_of(self, e)
	local s = self.state[e]

	if not s or s.gen ~= e.gen then
		s = { gen = e.gen, faded = false, p = 0, run = 0, seen = false, own_t = false }
		self.state[e] = s
	end

	return s
end

local function kept_full(self, e, s, t)
	local tags = self.w.tag_ids[e.unit]

	return self.w.units[e.unit].breed.is_boss or s.own_t and t - s.own_t < Ref.OWN_HIT or tags and #tags > 0
end

-- After a frame of dt seconds, with the setting at `opacity` (0 to 1) or, off, at false. Returns the records'
-- expected alphas by entry. Where a cover lies on a threshold to the last bit the model goes on from what the module
-- made of it (`even` counts them; `alone` the fades that one look decided).
function Model:after_frame(dt, opacity)
	local w, st = self.w, self.w.st
	local t = w.t
	local expected = {}
	-- The first frame after more than a second without the setting or the HUD: nothing was seen or on the screen before
	-- its look.
	local after_gap = false

	for _, unit in ipairs(self.hits) do
		local was = self.entries[unit]

		if was and was.e.gen == was.gen then
			local s = state_of(self, was.e)

			s.own_t = t

			-- A healthbar that is not on the screen has nothing to come back from.
			if not was.shown then
				s.faded, s.run, s.p = false, 0, 0
			end
		end
	end

	self.hits = {}

	if opacity then
		local since = t - self.last_t

		self.last_t = t

		if since > 1 or since < 0 then
			after_gap, self.next_look = true, t
			self.gaps = self.gaps + 1

			for _, e in pairs(st.by_unit) do
				if not e.dying then
					local s = state_of(self, e)

					s.faded, s.run, s.p, s.seen = false, 0, 0, false
				end
			end
		end

		if t >= self.next_look then
			self.next_look = t + Ref.LOOK
			self.look = self.look + 1
			self.looks = self.looks + 1

			local covers = Ref.covers(Ref.of_world(w))

			for unit, e in pairs(st.by_unit) do
				local cover = covers[unit]

				if cover or e.ri > 0 and not e.dying then
					local s = state_of(self, e)
					local alone = s.seen ~= self.look - 1

					s.seen = cover and self.look or false

					if alone then
						s.faded, s.run = false, 0
					end

					if not cover or kept_full(self, e, s, t) or cover < (s.faded and Ref.LEAVE or Ref.ENTER) then
						s.faded, s.run = false, 0
					else
						s.run = s.run + 1
						-- One look is enough for an enemy that the one before it did not see.
						s.faded = s.faded or alone or s.run >= Ref.LOOKS
					end

					-- Whole columns often make exactly three quarters (three of four), where the last bit decides.
					if cover and (math.abs(cover - Ref.ENTER) < 1e-9 or math.abs(cover - Ref.LEAVE) < 1e-9) then
						s.faded, s.run = e.cov, e.cov_run
						self.even = self.even + 1
					end

					self.alone = self.alone + (alone and s.faded and 1 or 0)

					local was = self.entries[unit]

					if after_gap or e.vis <= 0 or not (was and was.e == e and was.gen == e.gen and was.in_view) then
						s.p = s.faded and 1 or 0
					end
				end
			end
		end
	end

	for i = 1, st.n_recs do
		local e = st.recs[i]
		local s = state_of(self, e)

		if opacity then
			if s.own_t and t - s.own_t < Ref.OWN_HIT then
				s.faded, s.run = false, 0
			elseif s.faded and s.seen ~= self.look and not e.dying then
				-- No candidate's state outlasts a look that did not see it.
				s.faded, s.run, s.p = false, 0, 0
			end

			s.p = s.faded and min(1, s.p + dt / Ref.FADE) or not s.faded and max(0, s.p - dt / Ref.FADE)
			expected[e] = e.los * e.vis * (1 - s.p * (1 - opacity))
		else
			expected[e] = e.los * e.vis
		end
	end

	return expected
end

return Ref
