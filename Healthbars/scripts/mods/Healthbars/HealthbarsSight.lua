--- Line of sight for the healthbars above enemies: which records get a ray this frame, the rays and their results.
-- A ray goes from the camera to the bar's anchor, as a world marker's does. A hit on another unit's actor blocks it.
-- HealthbarsDraw.lua lists the records in view with something to show. Of those a new one, or one whose last result is
-- too old, comes first; the others are refreshed, the one longest in view since its last result first.
-- HealthbarsRecords.lua fades each record towards its last result, and gives up a ray without one after 0.5 s.
-- No table, closure or string is created per frame.

local Sight = {}

local math_sqrt = math.sqrt

--- Rays per frame, together at most 10, the world-marker element's batch.
-- One refresh ray, and a second one while more than REFRESH_SPLIT records have a result. Sight.dispatch has these two
-- built in, so changing REFRESH_RAYS_MANY alone does nothing.
local FIRST_RAYS_PER_FRAME = 8
local REFRESH_SPLIT = 5
local REFRESH_RAYS_MANY = 2

Sight.FIRST_RAYS_PER_FRAME = FIRST_RAYS_PER_FRAME
Sight.REFRESH_SPLIT = REFRESH_SPLIT
Sight.REFRESH_RAYS_MANY = REFRESH_RAYS_MANY

--- Takes a ray's result. The game mode manager hands it over outside the element's update and draw.
-- tab: st sight state
-- tab: ctx of the HUD that the ray was cast for
-- ?tab: e the record
-- int: gen the record's generation at the cast; another one means that the entry was released since
-- ?tab: hits
local function on_result(st, ctx, e, gen, hits)
	if ctx.destroyed or not e or e.gen ~= gen then
		st.n_ignored = st.n_ignored + 1

		return
	end

	local blocked = false

	if hits then
		local unit = e.unit
		local Actor_unit = st.Actor_unit

		for i = 1, #hits do
			local actor = hits[i][4]

			if actor and Actor_unit(actor) ~= unit then
				blocked = true

				break
			end
		end
	end

	if blocked and st.dev.los_clear then
		blocked = false
	end

	e.los_blocked = blocked
	e.los_age = 0
	e.los_pend = false
	e.los_stale = false
	e.los_t = ctx.now

	-- The first result decides at once. Later ones, and one for a record that began in clear view, are faded to.
	if not e.los_on then
		e.los_on = true
		e.los = blocked and 0 or 1
	end

	st.n_results = st.n_results + 1
end

--- Makes the state.
-- tab: deps Actor_unit (Actor.unit), Vector3, new_array (Script.new_array), and optional: warning(text) and dev, the
-- runtime's development knobs
-- treturn: tab
function Sight.new(deps)
	local first = deps.new_array(FIRST_RAYS_PER_FRAME)
	local first_own = deps.new_array(FIRST_RAYS_PER_FRAME)

	for i = 1, FIRST_RAYS_PER_FRAME do
		first[i] = false
		first_own[i] = false
	end

	return {
		Actor_unit = deps.Actor_unit,
		Vector3 = deps.Vector3,
		warning = deps.warning or false,
		dev = deps.dev or { los_clear = false },
		ctx = false,
		enabled = false,
		game_mode = false,
		raycast_object = false,
		warned = false,
		-- This frame's first rays, and whether each is an own hit.
		first = first,
		first_own = first_own,
		-- Counters for the tests.
		n_first_rays = 0,
		n_refresh_rays = 0,
		n_results = 0,
		n_ignored = 0,
	}
end

--- Starts line of sight for one HUD. Without a raycast object every bar counts as in clear view, with one warning.
-- tab: st
-- ?tab: game_mode the game mode manager
function Sight.attach(st, game_mode)
	Sight.detach(st)

	local ctx = {
		destroyed = false,
		now = 0,
		cb = false,
	}

	--- Hands a result on. The game mode manager clears `data` after the call.
	-- param: id
	-- tab: data the record and its generation, as given to add_safe_raycast
	-- ?tab: hits
	ctx.cb = function(id, data, hits)
		on_result(st, ctx, data[1], data[2], hits)
	end

	local ok, raycast_object = false, nil

	if game_mode then
		ok, raycast_object = pcall(game_mode.create_safe_raycast_object, game_mode, "all", "types", "both",
			"collision_filter", "filter_interactable_line_of_sight_marker_check")
	end

	st.ctx = ctx

	if ok and raycast_object then
		st.enabled = true
		st.game_mode = game_mode
		st.raycast_object = raycast_object
	elseif not st.warned then
		st.warned = true

		local warning = st.warning

		if warning then
			warning("Healthbars: no line-of-sight raycasts in this HUD; every bar counts as in clear view")
		end
	end
end

--- Stops line of sight. Results of rays still on their way are ignored.
-- tab: st
function Sight.detach(st)
	local ctx = st.ctx

	if ctx then
		ctx.destroyed = true
	end

	st.ctx = false
	st.enabled = false
	st.game_mode = false
	st.raycast_object = false
end

--- Sets the time of the element's update, which the results that arrive after it are stamped with.
-- tab: st
-- number: t
function Sight.set_time(st, t)
	local ctx = st.ctx

	if ctx then
		ctx.now = t
	end
end

--- Casts a ray from the camera to a record's anchor.
-- tab: st
-- tab: ctx
-- tab: e the record
-- param: camera_position Vector3
-- number: cx its elements
-- number: cy
-- number: cz
-- treturn: bool false when the anchor is at the camera
local function cast(st, ctx, e, camera_position, cx, cy, cz)
	local distance = math_sqrt(e.d2)

	if distance <= 0 then
		return false
	end

	st.game_mode:add_safe_raycast(st.raycast_object, camera_position,
		st.Vector3((e.ax - cx) / distance, (e.ay - cy) / distance, (e.az - cz) / distance), distance, ctx.cb, e,
		e.gen)
	e.los_pend = true
	e.los_pend_t = ctx.now

	return true
end

--- Picks and casts this frame's rays. Every listed record counts one more frame in view and loses its own-hit mark.
-- tab: st
-- tab: list the records in view with something to show, with anchor (ax, ay, az) and squared distance (d2)
-- int: n
-- param: camera_position Vector3
-- number: cx its elements
-- number: cy
-- number: cz
function Sight.dispatch(st, list, n, camera_position, cx, cy, cz)
	if n == 0 then
		return
	end

	local ctx = st.ctx

	if not st.enabled then
		-- No raycasts: clear view.
		for i = 1, n do
			local e = list[i]

			e.rep_local = false
			e.los_on = true
			e.los_blocked = false
			e.los = 1
		end

		return
	end

	local first = st.first
	local first_own = st.first_own
	local n_first = 0
	local n_refreshable = 0
	local best, best_age, best_d2 = false, -1, 0
	local second, second_age, second_d2 = false, -1, 0

	for i = 1, n do
		local e = list[i]
		local own = e.rep_local
		local age = e.los_age + 1

		e.rep_local = false
		e.los_age = age

		if e.los_t < 0 or e.los_stale then
			if not e.los_pend then
				if n_first < FIRST_RAYS_PER_FRAME then
					n_first = n_first + 1
					first[n_first] = e
					first_own[n_first] = own
				elseif own then
					-- An own hit takes the place of the last other one.
					for j = n_first, 1, -1 do
						if not first_own[j] then
							first[j] = e
							first_own[j] = true

							break
						end
					end
				end
			end
		else
			n_refreshable = n_refreshable + 1

			if not e.los_pend then
				local d2 = e.d2

				if age > best_age or age == best_age and d2 < best_d2 then
					second, second_age, second_d2 = best, best_age, best_d2
					best, best_age, best_d2 = e, age, d2
				elseif age > second_age or age == second_age and d2 < second_d2 then
					second, second_age, second_d2 = e, age, d2
				end
			end
		end
	end

	for i = 1, n_first do
		local e = first[i]

		first[i] = false

		if cast(st, ctx, e, camera_position, cx, cy, cz) then
			st.n_first_rays = st.n_first_rays + 1
		end
	end

	if best and cast(st, ctx, best, camera_position, cx, cy, cz) then
		st.n_refresh_rays = st.n_refresh_rays + 1
	end

	if second and n_refreshable > REFRESH_SPLIT and cast(st, ctx, second, camera_position, cx, cy, cz) then
		st.n_refresh_rays = st.n_refresh_rays + 1
	end
end

return Sight
