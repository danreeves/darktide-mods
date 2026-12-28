--- Fades the healthbars of enemies that stand mostly behind other enemies (Fade healthbars behind other enemies).
-- Every LOOK_INTERVAL a look works out how much of each enemy's body the nearer living enemies cover, from positions
-- alone, without a ray. An entry's fields: cov, whether it is to be faded; cov_p, how far it is, from 0 to 1; cov_run,
-- the looks in a row; cov_look, the last look that saw it (-1: none); own_t, the local player's last hit.
-- Candidates are judged too, so a healthbar that appears on a covered enemy starts faded instead of flashing up.
-- No table, closure or string is created per frame or look.

local Cover = {}

local math_ceil = math.ceil
local math_floor = math.floor
local math_tan = math.tan

--- An enemy covered to ENTER or more in LOOKS looks in a row fades. One covered less than LEAVE comes back at the next
-- look. Times in seconds.
local LOOK_INTERVAL = 0.2
local ENTER = 0.75
local LEAVE = 0.4
local LOOKS = 3
local FADE_TIME = 0.3
local OWN_HIT_TIME = 3
--- Seconds without an update (the setting off, the HUD hidden) after which one look decides anew.
local GAP = 1

local COLUMN = 4
--- 3840 units, a 32:9 screen. On a wider one the middle of it counts.
local MAX_COLUMNS = 960
local MAX_WIDTH = MAX_COLUMNS * COLUMN
--- Depth buckets of 0.25 m up to 26 m; healthbars reach 25 m.
local BUCKETS_PER_METER = 4
local N_BUCKETS = 104
local MIN_DEPTH = 0.4
local MAX_DEPTH = 25.9

--- Half a body's width as a share of its breed's height, an estimate: legs, trunk and arms together.
local HALF_WIDTH = 0.15
local HALF_WIDTH_LARGE = 0.19
local DEFAULT_HEIGHT = 1.9

Cover.LOOK_INTERVAL = LOOK_INTERVAL
Cover.FADE_TIME = FADE_TIME
Cover.OWN_HIT_TIME = OWN_HIT_TIME

--- Makes the state.
-- tab: deps the engine's functions by name, has_extension (ScriptUnit.has_extension), resolution (RESOLUTION_LOOKUP),
-- new_array (Script.new_array) and, optional, warning(text)
-- treturn: tab
function Cover.new(deps)
	local new_array = deps.new_array

	return {
		to_elements = deps.Vector3_to_elements,
		world_position = deps.Unit_world_position,
		camera_position = deps.Camera_local_position,
		camera_rotation = deps.Camera_local_rotation,
		vertical_fov = deps.Camera_vertical_fov,
		right = deps.Quaternion_right,
		up = deps.Quaternion_up,
		forward = deps.Quaternion_forward,
		has_extension = deps.has_extension,
		resolution = deps.resolution,
		warning = deps.warning or false,
		warned = false,
		look = 0,
		next_look = 0,
		last_t = -GAP,
		-- The bodies of a look, with the next one in the same depth bucket and the entry; each bucket's first body; and
		-- each column's covered stretch.
		column_from = new_array(256),
		column_to = new_array(256),
		top = new_array(256),
		foot = new_array(256),
		next = new_array(256),
		entry = new_array(256),
		first = new_array(N_BUCKETS),
		covered_top = new_array(MAX_COLUMNS),
		covered_foot = new_array(MAX_COLUMNS),
		-- A breed's height and half width in metres.
		height_of = {},
		half_of = {},
	}
end

--- Works out a breed's height and half width in metres and keeps them.
-- tab: st
-- tab: breed
-- treturn: number height
local function measure(st, breed)
	local base = breed.base_height or DEFAULT_HEIGHT
	local range = breed.size_variation_range
	local tags = breed.tags
	local large = tags and (tags.ogryn or tags.monster)
	local height = range and base * (range[1] + range[2]) * 0.5 or base

	st.height_of[breed] = height
	st.half_of[breed] = base * (large and HALF_WIDTH_LARGE or HALF_WIDTH)

	return height
end

--- Checks whether a covered enemy keeps its full strength: a boss, a tagged one, or one the local player just hit.
-- tab: e entry
-- number: t
-- ?tab: tag_system
-- treturn: bool
local function exempt(e, t, tag_system)
	local breed = e.breed

	if breed and breed.is_boss or t - e.own_t < OWN_HIT_TIME then
		return true
	end

	local ids = tag_system and tag_system:unit_tag_ids(e.unit)

	return ids and ids[1] ~= nil or false
end

--- Decides after a look whether an entry is to be faded.
-- tab: e entry
-- number: cover share of its body that is covered, from 0 to 1
-- int: look number of the look
-- number: t
-- ?tab: tag_system
local function judge(e, cover, look, t, tag_system)
	local cov, run = e.cov, e.cov_run

	-- The last look did not see it (out of view, a new entry): this one decides alone.
	if e.cov_look ~= look - 1 then
		cov, run = false, LOOKS - 1
	end

	if cover < (cov and LEAVE or ENTER) or exempt(e, t, tag_system) then
		cov, run = false, 0
	elseif not cov then
		run = run + 1
		cov = run >= LOOKS
	end

	e.cov = cov
	e.cov_run = run
	e.cov_look = look

	-- Not on screen: nothing to fade, it appears as it should be.
	if e.vis <= 0 or not e.in_view then
		e.cov_p = cov and 1 or 0
	end
end

--- Takes a look: every enemy's body as an upright rectangle on a screen 1080 units high, from near to far.
-- Each column of COLUMN units keeps one covered stretch. A body that doesn't touch it takes its place, so a gap
-- between two bodies, one above the other, never counts. What can't be targeted (a fly swarm) covers nothing.
-- tab: st
-- tab: records state of HealthbarsRecords.lua
-- number: t
-- param: camera
-- tab: enemies array of units
-- ?tab: tag_system
local function take_look(st, records, t, camera, enemies, tag_system)
	local to_elements, world_position, has_extension = st.to_elements, st.world_position, st.has_extension
	local column_from, column_to, top, foot = st.column_from, st.column_to, st.top, st.foot
	local next_body, entry, first = st.next, st.entry, st.first
	local covered_top, covered_foot = st.covered_top, st.covered_foot
	local height_of, half_of = st.height_of, st.half_of
	local by_unit = records.by_unit
	local health_alive, alive = HEALTH_ALIVE, ALIVE
	local look = st.look + 1
	local resolution = st.resolution
	local width = 1080 * resolution.width / resolution.height

	if width > MAX_WIDTH then
		width = MAX_WIDTH
	end

	local columns = math_ceil(width / COLUMN)

	st.look = look

	local ox, oy, oz = to_elements(st.camera_position(camera))
	local rotation = st.camera_rotation(camera)
	local rx, ry, rz = to_elements(st.right(rotation))
	local ux, uy, uz = to_elements(st.up(rotation))
	local fx, fy, fz = to_elements(st.forward(rotation))
	local focal = 540 / math_tan(st.vertical_fov(camera) * 0.5)
	local centre = width * 0.5
	local n = 0

	for b = 1, N_BUCKETS do
		first[b] = 0
	end

	for c = 1, columns do
		covered_top[c] = 1e5
		covered_foot[c] = -1e5
	end

	for i = 1, #enemies do
		local unit = enemies[i]

		if health_alive[unit] and alive[unit] then
			local e = by_unit[unit]
			local breed = e and e.breed

			if not breed then
				local unit_data = has_extension(unit, "unit_data_system")

				breed = unit_data and unit_data:breed()
			end

			if breed and not breed.is_untargetable then
				local px, py, pz = to_elements(world_position(unit, 1))
				local dx, dy, dz = px - ox, py - oy, pz - oz
				local depth = fx * dx + fy * dy + fz * dz

				if depth > MIN_DEPTH and depth < MAX_DEPTH then
					local scale = focal / depth
					local height = height_of[breed] or measure(st, breed)
					local bx = centre + (rx * dx + ry * dy + rz * dz) * scale
					local bw = half_of[breed] * scale
					local c0 = math_floor((bx - bw) / COLUMN + 0.5) + 1
					local c1 = math_floor((bx + bw) / COLUMN - 0.5) + 1

					if c0 < 1 then
						c0 = 1
					end

					if c1 > columns then
						c1 = columns
					end

					if c0 <= c1 then
						local by = 540 - (ux * dx + uy * dy + uz * dz) * scale
						local b = math_floor(depth * BUCKETS_PER_METER) + 1

						n = n + 1
						column_from[n], column_to[n], foot[n], top[n] = c0, c1, by, by - height * scale
						entry[n] = e or false
						next_body[n] = first[b]
						first[b] = n
					end
				end
			end
		end
	end

	for b = 1, N_BUCKETS do
		-- Only bodies two or more buckets nearer, 0.25 m at least, cover this bucket's. Those one bucket nearer are
		-- added after it, for the next bucket.
		local i = first[b]

		while i ~= 0 do
			local e = entry[i]

			if e then
				local c0, c1, high, low = column_from[i], column_to[i], top[i], foot[i]
				local sum = 0

				for c = c0, c1 do
					local from, to = covered_top[c], covered_foot[c]

					if from < low and to > high then
						sum = sum + ((to < low and to or low) - (from > high and from or high))
					end
				end

				entry[i] = false
				judge(e, sum / ((c1 - c0 + 1) * (low - high)), look, t, tag_system)
			end

			i = next_body[i]
		end

		if b > 1 then
			i = first[b - 1]

			while i ~= 0 do
				local high, low = top[i], foot[i]

				for c = column_from[i], column_to[i] do
					local from, to = covered_top[c], covered_foot[c]

					if high > to or low < from then
						covered_top[c], covered_foot[c] = high, low
					else
						if high < from then
							covered_top[c] = high
						end

						if low > to then
							covered_foot[c] = low
						end
					end
				end

				i = next_body[i]
			end
		end
	end

	-- The records this look did not see: out of view, too near or too far. A dying one keeps what it had.
	local recs = records.recs

	for i = 1, records.n_recs do
		local e = recs[i]

		if e.cov_look ~= look and not e.dying then
			judge(e, 0, look, t, tag_system)
			e.cov_look = -1
		end
	end

	-- The candidates it did not see: what an earlier look found is out of date.
	local cands = records.cands

	for i = 1, records.n_cands do
		local e = cands[i]

		if e.cov and e.cov_look ~= look then
			e.cov = false
			e.cov_p = 0
		end
	end
end

--- Takes a look at the enemies of the player's side. Without the side's list nothing fades, with one warning.
-- tab: st
-- tab: records state of HealthbarsRecords.lua
-- number: t
-- ?tab: parent the HUD
local function look_around(st, records, t, parent)
	local camera = parent and parent:player_camera()

	if not camera then
		return
	end

	local state = Managers.state
	local extensions = state and state.extension
	local side_system = extensions and extensions:system("side_system")
	local side = side_system and side_system:get_side_from_name("heroes")
	local enemies = side and side:relation_units("enemy")

	if enemies then
		take_look(st, records, t, camera, enemies, extensions:system("smart_tag_system"))
	elseif st.warning and not st.warned then
		st.warned = true
		st.warning("Healthbars: the enemies' list is not as expected; healthbars behind other enemies don't fade")
	end
end

--- One frame: the look when it is due, then the fades. Runs after Records.update, which writes the alpha it scales.
-- tab: st
-- tab: records state of HealthbarsRecords.lua
-- number: dt
-- number: t
-- ?tab: parent the HUD
-- number: opacity what a faded healthbar keeps, from 0 to 1
function Cover.update(st, records, dt, t, parent, opacity)
	-- Records.update wrote no alpha in this frame.
	if records.last_t ~= t then
		return
	end

	local since = t - st.last_t

	st.last_t = t

	if since > GAP or since < 0 then
		-- Nothing was faded meanwhile (HUD hidden, setting off), so the look below decides alone and shows at once.
		for _, e in pairs(records.by_unit) do
			if not e.dying then
				e.cov = false
				e.cov_p = 0
				e.cov_look = -1
				e.in_view = false
			end
		end

		st.next_look = t
	end

	if t >= st.next_look then
		st.next_look = t + LOOK_INTERVAL
		look_around(st, records, t, parent)
	end

	local recs = records.recs
	local step = dt / FADE_TIME
	local loss = 1 - opacity

	for i = 1, records.n_recs do
		local e = recs[i]
		local p = e.cov_p

		if e.cov and t - e.own_t < OWN_HIT_TIME then
			e.cov = false
		end

		if e.cov then
			if p < 1 then
				p = p + step
				p = p < 1 and p or 1
				e.cov_p = p
			end
		elseif p > 0 then
			p = p - step
			p = p > 0 and p or 0
			e.cov_p = p
		end

		if p > 0 then
			e.alpha = e.alpha * (1 - p * loss)
		end
	end
end

return Cover
