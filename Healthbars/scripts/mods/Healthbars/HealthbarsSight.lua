-- Line of sight for Path R's healthbar HUD element: which records get a ray this frame, the rays,
-- and their results. HealthbarsRecords.lua fades each record's line of sight towards its last
-- result at 10/s and drops a ray that got no result within 0.5 s; this file casts the rays and
-- writes the results.
--
-- The rays are the world-marker element's: one safe raycast object per HUD with the vanilla filter
-- [src hud_element_world_markers.lua:54-55], cast from the camera's local position towards the
-- bar's anchor, as long as the distance to it [src hud_element_world_markers.lua:808-822]. A hit on
-- any actor of another unit blocks the view [src hud_element_world_markers.lua:837-858].
--
-- Which records get a ray. HealthbarsDraw.lua lists the records that are in view this frame with
-- something to show (vis > 0 and the bar on), in spawn order, with their anchor and squared
-- distance. Of those:
-- - First rays, at most FIRST_RAYS_PER_FRAME per frame: records without a result yet, and records
--   whose last result is too old to reuse (los_stale, set by HealthbarsRecords). They go in spawn
--   order, except that the local player's own melee and ranged hits go first. A new record shows
--   nothing until its first result and then snaps to it ("settle"), and so does one that comes
--   back with only an old result; its own hits get no head start beyond the earlier ray, so a bar
--   behind a wall never flashes.
-- - Refresh rays for records that have a result: REFRESH_RAYS_MANY per frame while more than
--   REFRESH_SPLIT records have one, else 1. The record with the most frames in view since its last
--   result goes first, the nearer one on a tie, as the world-marker element sorts its queue
--   [src hud_element_world_markers.lua:11-23, 485-486]. With E such records and a result two frames
--   after the ray [inferred game_mode_manager.lua:120-148, 368-390], each is refreshed every
--   max(ceil(E / rays), 2) frames. The world-marker element casts up to 10 rays every 5th frame
--   [src hud_element_world_markers_settings.lua:6-7; hud_element_world_markers.lua:247-249], a
--   refresh every 5 * ceil(E / 10) frames, shared with every other marker; so no record waits
--   longer than its marker would.
-- A record with a ray in flight gets no other.
--
-- A result counts only for the entry's generation (a released and reused entry ignores it) and
-- only while the HUD it was cast for is still attached: each attach makes a new context, and the
-- old one's closure, which rays still in the game mode manager's queue call, is marked destroyed.
--
-- Nothing here requires a file or reads a global. Sight.new gets the engine's functions through
-- `deps`. No table, closure or string is created per frame.
--
-- Labels in comments: [src F:n] confirmed in the source, [inferred] follows from the cited code
-- but was not observed, [hypothesis] still to be checked in the game.

local Sight = {}

local math_sqrt = math.sqrt

-- Rays per frame. Together at most 10, the world-marker element's batch.
local FIRST_RAYS_PER_FRAME = 8
local REFRESH_SPLIT = 5
local REFRESH_RAYS_MANY = 2

Sight.FIRST_RAYS_PER_FRAME = FIRST_RAYS_PER_FRAME
Sight.REFRESH_SPLIT = REFRESH_SPLIT
Sight.REFRESH_RAYS_MANY = REFRESH_RAYS_MANY

-- A ray result. Runs when the game mode manager hands it over, outside the element's update and
-- draw; `data` is only valid during the call [src game_mode_manager.lua:70-93].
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

	-- The development knob los_clear: every result counts as clear.
	if blocked and st.dev.los_clear then
		blocked = false
	end

	e.los_blocked = blocked
	e.los_age = 0
	e.los_pend = false
	e.los_stale = false
	e.los_t = ctx.now

	-- Settle: the first result decides at once. With a result already in hand, or when the record
	-- started with a value (the "fade" policy, los_assume_clear), HealthbarsRecords fades towards it.
	if not e.los_on then
		e.los_on = true
		e.los = blocked and 0 or 1
	end

	st.n_results = st.n_results + 1
end

-- deps:
--   Actor_unit  Actor.unit
--   Vector3     the Vector3 constructor, for ray directions
--   new_array   Script.new_array
--   warning     function(text), for one-time warnings
--   dev         the runtime's development knobs (los_clear), optional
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
		-- Attach state.
		ctx = false,
		enabled = false,
		game_mode = false,
		raycast_object = false,
		warned = false,
		-- This frame's first rays, and whether each is an own hit.
		first = first,
		first_own = first_own,
		-- Counters, for the harness and the tests.
		n_first_rays = 0,
		n_refresh_rays = 0,
		n_results = 0,
		n_ignored = 0,
	}
end

-- Starts line of sight for one HUD with the game mode manager (Managers.state.game_mode). Without
-- a raycast object (no manager, or no physics world to cast in) line of sight is off: every bar
-- counts as in clear view, and one warning is logged.
function Sight.attach(st, game_mode)
	Sight.detach(st)

	local ctx = {
		destroyed = false,
		now = 0,
		cb = false,
	}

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

-- Stops line of sight: results of rays still on their way are ignored.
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

-- The time of the element's update, stamped on the results that arrive after it.
function Sight.set_time(st, t)
	local ctx = st.ctx

	if ctx then
		ctx.now = t
	end
end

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

-- Picks and casts this frame's rays. `list[1..n]` are the records in view with something to show,
-- in spawn order, with their anchor (ax, ay, az) and squared distance (d2) from this frame's camera
-- position; `camera_position` is that position as a Vector3 and cx, cy, cz its elements. Every
-- listed record counts one more frame in view since its last result; an own-hit mark is used up.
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
