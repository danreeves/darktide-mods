--- The life of the healthbar HUD element (HudElementHealthbarsOverhead.lua), and what it does per frame.
-- It connects four files to the game: HealthbarsRecords.lua (which enemies are tracked and what their bars show),
-- HealthbarsSight.lua (line of sight), HealthbarsCover.lua (the fade behind other enemies) and HealthbarsDraw.lua.
-- The element looks the runtime's functions up at every call, so a test can swap them. Each does nothing for an
-- element that isn't the attached one. No table, closure or string is created per frame.

local Runtime = {}

local pairs = pairs
local pcall = pcall
local rawget = rawget

Runtime.CLASS_NAME = "HudElementHealthbarsOverhead"
Runtime.FILENAME = "Healthbars/scripts/mods/Healthbars/HudElementHealthbarsOverhead"
--- The world-marker element's groups in the mission HUD, so the bars show exactly when world markers do.
Runtime.VISIBILITY_GROUPS = { "alive", "communication_wheel", "player_in_danger_zone" }
--- Game modes without the element: the hubs, which have no enemies.
Runtime.EXCLUDED_GAME_MODES = {
	hub = true,
	hub_singleplay = true,
	prologue_hub = true,
}

--- UIManager triggers it after it has created a player or spectator HUD.
local HUD_CREATED_EVENT = "event_player_hud_created"

local EXCLUDED_GAME_MODES = Runtime.EXCLUDED_GAME_MODES

--- By session manager: the gameplay time of the session's first HUD (mark_session), on a client.
-- Weak keys, so it keeps no ended session's manager alive.
local ANCHORS = setmetatable({}, { __mode = "k" })

--- Makes the runtime. The states of the four files are built at the first attach.
-- tab: deps
--   mod, template                 the mod, and the core's table (HealthbarsCore.lua)
--   Records, Sight, Cover, Draw, Numbers  the tables of the files with these names
--   HudHealthBarLogic             the game's class
--   features_of(unit)             the unit's breed features, or nil, and its breed
--   refresh_behavior()            updates the mod's Psykhanium flags, before the settings are read
--   natives()                     the engine's functions that `build` hands on
--   warning(text), log_error(text, callstack), los_policy  optional; los_policy is for the records
-- treturn: tab the runtime, which the element finds as mod._hb_runtime
function Runtime.new(deps)
	local mod = deps.mod
	local Records = deps.Records
	local Sight = deps.Sight
	local Cover = deps.Cover
	local Draw = deps.Draw
	local Numbers = deps.Numbers
	local features_of = deps.features_of
	local refresh_behavior = deps.refresh_behavior
	local warning = deps.warning or function(text)
		mod:warning(text)
	end

	local log_error = deps.log_error or function(text, callstack)
		mod:error("%s", text)
		mod:info("%s", callstack)
	end

	local Records_poll_ring = Records.poll_ring
	local Records_update = Records.update
	local Records_spawn = Records.spawn
	local Sight_set_time = Sight.set_time
	local Sight_dispatch = Sight.dispatch
	local Cover_update = Cover.update
	local Draw_draw = Draw.draw

	--- The settings snapshot (Records.read_settings) and the development knobs. They outlast detach and attach.
	local cfg = {}
	local dev = {
		-- Every seeded candidate becomes a record, and every record keeps its window open.
		force_visible = false,
		-- The draw returns before any camera work.
		sleep = false,
		-- New records start in clear view instead of waiting for their first ray. A blocked result still fades them.
		los_assume_clear = false,
		-- Every ray result counts as clear. The rays still go out, so a measurement keeps their cost.
		los_clear = false,
		-- The draw also counts where Camera.inside_frustum and its own test disagree.
		frustum_check = false,
		-- Overlapping bars lie on each other in spawn order instead of the nearest on top.
		spawn_order = false,
	}

	-- Built at the first attach.
	local records, sight, cover, drawing = false, false, false, false
	local has_extension = false
	local font_data = false

	local R = {
		cfg = cfg,
		dev = dev,
		-- The element of the current HUD, and that HUD.
		attached = false,
		parent = false,
		records = false,
		sight = false,
		cover = false,
		drawing = false,
		listening = false,
		warned_attach = false,
		hud_warned = false,
		-- Called for each created HUD, the spectator's too. Healthbars.lua sets it.
		on_hud_created = false,
		-- Counters for the tests, from n_drawn on of the last draw.
		n_attaches = 0,
		n_detaches = 0,
		-- HUDs whose healthbars an error turned off (R.fail).
		n_failures = 0,
		n_drawn = 0,
		n_texts = 0,
		n_dps = 0,
		n_grid_records = 0,
		n_grid_icons = 0,
		n_grid_texts = 0,
		n_grid_glyphs = 0,
		get_status = deps.template.get_status,
	}

	--- Checks whether a HUD gets the element. UIHud asks before it requires the file, so a false costs nothing.
	-- Only the spectator HUD has a renderer name. It gets no element.
	-- ?tab: params of the HUD
	-- treturn: bool
	local function validate(params)
		if not mod:is_enabled() or params and params.renderer_name ~= nil then
			return false
		end

		local state = Managers.state
		local game_mode = state and state.game_mode
		local game_mode_name = game_mode and game_mode:game_mode_name() or "hub"

		return not EXCLUDED_GAME_MODES[game_mode_name]
	end

	R.validate = validate

	--- What Healthbars.lua registers with DMF.
	-- No allowed_game_modes: through DMF they would create an element that never becomes visible.
	R.element_settings = {
		class_name = Runtime.CLASS_NAME,
		filename = Runtime.FILENAME,
		use_hud_scale = true,
		visibility_groups = {
			Runtime.VISIBILITY_GROUPS[1],
			Runtime.VISIBILITY_GROUPS[2],
			Runtime.VISIBILITY_GROUPS[3],
		},
		validation_function = validate,
	}

	--- Builds the states with the engine's functions, at the first attach and at the next one after an error (R.fail).
	local function build()
		local natives = deps.natives()

		has_extension = natives.has_extension
		font_data = natives.font_data
		records = Records.new({
			HudHealthBarLogic = deps.HudHealthBarLogic,
			template = deps.template,
			cfg = cfg,
			dev = dev,
			has_extension = has_extension,
			game_object_field = natives.game_object_field,
			new_array = natives.new_array,
			new_map = natives.new_map,
			warning = warning,
			los_policy = deps.los_policy,
			Numbers = Numbers,
			draws_numbers = true,
			draws_dps = true,
			draws_labels = true,
			Localize = natives.Localize,
			polls_status = true,
			draws_status = true,
			draws_grid = true,
		})
		sight = Sight.new({
			Actor_unit = natives.Actor_unit,
			Vector3 = natives.Vector3,
			new_array = natives.new_array,
			warning = warning,
			dev = dev,
		})
		cover = Cover.new({
			Vector3_to_elements = natives.Vector3_to_elements,
			Unit_world_position = natives.Unit_world_position,
			Camera_local_position = natives.Camera_local_position,
			Camera_local_rotation = natives.Camera_local_rotation,
			Camera_vertical_fov = natives.Camera_vertical_fov,
			Quaternion_right = natives.Quaternion_right,
			Quaternion_up = natives.Quaternion_up,
			Quaternion_forward = natives.Quaternion_forward,
			has_extension = has_extension,
			resolution = natives.resolution,
			new_array = natives.new_array,
			warning = warning,
		})
		drawing = Draw.new({
			template = deps.template,
			Gui2_rect = natives.Gui2_rect,
			Gui2_bitmap = natives.Gui2_bitmap,
			Gui2_slug_text = natives.Gui2_slug_text,
			Gui_RenderPass = natives.Gui_RenderPass,
			Color_create = natives.Color_create,
			Vector3 = natives.Vector3,
			Vector3_to_elements = natives.Vector3_to_elements,
			Unit_world_position = natives.Unit_world_position,
			Unit_has_node = natives.Unit_has_node,
			Unit_node = natives.Unit_node,
			Camera_local_position = natives.Camera_local_position,
			Camera_local_rotation = natives.Camera_local_rotation,
			Quaternion_forward = natives.Quaternion_forward,
			Camera_near_range = natives.Camera_near_range,
			Camera_inside_frustum = natives.Camera_inside_frustum,
			Camera_world_to_screen = natives.Camera_world_to_screen,
			dev = dev,
			RENDER_PASS_LAYER = natives.RENDER_PASS_LAYER,
			bor = natives.bor,
			resolution = natives.resolution,
			new_array = natives.new_array,
			Numbers = Numbers,
			num_pool = records.num_pool,
			span = records.span,
			status_text_options = natives.status_text_options,
		})
		R.records = records
		R.sight = sight
		R.cover = cover
		R.drawing = drawing
	end

	--- Sets the status engine's hot-join mark for this game session: on a client, the gameplay time of its first HUD.
	-- Cleared first, so a host or an unmarked session never keeps an earlier session's. Each bind marks it, but also
	-- each created HUD and the mod's enable: a client that joins dead or downed gets the spectator HUD first, without a
	-- bind, and its boss bars show times too. Without the gameplay timer the next bind or HUD tries again.
	local function mark_session()
		local state = Managers.state
		local session_manager = state and state.game_session
		local Status = deps.template.get_status()

		Status.set_join_anchor(false)

		if not session_manager or session_manager:is_server() then
			return
		end

		local anchor = ANCHORS[session_manager]

		if anchor == nil then
			local time_manager = Managers.time

			if not (time_manager and time_manager:has_timer("gameplay")) then
				return
			end

			anchor = time_manager:time("gameplay")
			ANCHORS[session_manager] = anchor
		end

		Status.set_join_anchor(anchor)
	end

	--- Starts the records with this game session's managers. A second bind drops what the first tracked.
	local function bind()
		local state = Managers.state
		local session_manager = state and state.game_session
		local is_server = session_manager and session_manager:is_server() or false

		Records.bind(records, is_server, session_manager, state and state.unit_spawner, state and state.attack_report)
		mark_session()
	end

	--- Hands every living unit of the health system to the records, which track the enabled breeds and read each now.
	-- treturn: int number of units tracked
	local function scan()
		local state = Managers.state
		local extension_manager = state and state.extension
		local health_system = extension_manager and extension_manager:system("health_system")
		local unit_to_extension_map = health_system and health_system._unit_to_extension_map
		local health_alive = HEALTH_ALIVE

		if not unit_to_extension_map or not health_alive then
			return 0
		end

		local count = 0

		for unit, extension in pairs(unit_to_extension_map) do
			if health_alive[unit] then
				-- Both results: a call in the middle of an argument list keeps only its first.
				local features, breed = features_of(unit)

				if Records_spawn(records, unit, extension, features, true, breed) then
					count = count + 1
				end
			end
		end

		return count
	end

	--- Reads the settings again: when a setting, the mod's state or the game state changes, and at attach.
	-- While the mod is inactive nothing updates the records, so a new bind empties them.
	function R.refresh_cfg()
		refresh_behavior()
		Records.read_settings(cfg, mod)
		Numbers.set_rules(cfg.texts)

		if drawing then
			Draw.set_texts(drawing, cfg.texts)
		end

		if records and records.bound and not cfg.active and (records.n_recs > 0 or records.n_cands > 0) then
			bind()
		end
	end

	--- Stops the line of sight, empties the records and detaches the drawing.
	local function detach_state()
		Sight.detach(sight)
		Records.wipe(records)
		Draw.detach(drawing)
		R.attached = false
		R.parent = false
		R.n_detaches = R.n_detaches + 1
	end

	--- Takes the element of a new HUD, from its init: a new line-of-sight context, and a scan for the living enemies.
	-- tab: element
	-- tab: parent the HUD
	function R.attach(element, parent)
		if R.attached and R.attached ~= element then
			if not R.warned_attach then
				R.warned_attach = true
				warning("Healthbars: a second overhead healthbar element replaced the first")
			end

			-- First, so that R.fail takes an error in here too
			R.attached = element
			detach_state()
		end

		R.attached = element
		R.parent = parent

		if not records then
			build()
		end

		R.n_attaches = R.n_attaches + 1
		Draw.attach_text(drawing, font_data and font_data(deps.template.get_text_style().font_type))
		R.refresh_cfg()
		bind()

		local state = Managers.state

		Sight.attach(sight, state and state.game_mode)
		scan()
	end

	--- Lets go of the element when its HUD is destroyed. Rays still on their way are ignored.
	-- ?tab: element
	function R.detach(element)
		if not element or element ~= R.attached then
			return
		end

		detach_state()
	end

	--- The call stack of the last error, from R.on_error for R.fail.
	local callstack = false

	--- Message handler of the element's protected calls. It runs where the error happened, with the call stack intact.
	-- param: err
	-- treturn: param err
	function R.on_error(err)
		local engine_callstack = Script and Script.callstack

		callstack = engine_callstack and engine_callstack() or false

		return err
	end

	--- Lets go of the HUD that failed: rays still on their way are ignored, and no file's own table holds it.
	-- Only plain writes, which half changed states take too.
	-- ?tab: old_sight
	-- ?tab: old_drawing
	local function let_go(old_sight, old_drawing)
		if old_sight then
			Sight.detach(old_sight)
		end

		if old_drawing then
			Draw.detach(old_drawing)
		end

		local _, _, Renewals = deps.template.get_status()

		Renewals.reset()
	end

	--- Turns the healthbars above enemies off for the rest of this HUD after an error in the element, with one message.
	-- An error can leave any state half changed, so none is used again. The next attach builds new ones.
	-- tab: element
	-- param: err
	function R.fail(element, err)
		if element ~= R.attached then
			return
		end

		local old_sight, old_drawing = sight, drawing

		records, sight, cover, drawing = false, false, false, false
		R.records = false
		R.sight = false
		R.cover = false
		R.drawing = false
		R.attached = false
		R.parent = false
		R.n_failures = R.n_failures + 1
		-- The message below says it already
		R.hud_warned = true
		pcall(let_go, old_sight, old_drawing)
		-- DMF and the game's notification feed, which other mods hook, pass the message on
		pcall(log_error, "The healthbars above enemies are off until you respawn or start the next mission, because of an error: "
			.. tostring(err), callstack or "no call stack")
		callstack = false
	end

	--- Notes a death. The event runs inside the kill, so this only marks the entry; the next update reads the death.
	-- tab: element
	-- param: unit
	function R.on_unit_died(element, unit)
		if element ~= R.attached then
			return
		end

		local t = records.last_t

		Records.on_unit_died(records, unit, t >= 0 and t or 0)
	end

	--- Takes a new unit from the health extension's init hook, on the host and on a client.
	-- Records.spawn first releases an entry that the unit handle still has, whatever the unit is.
	-- param: unit
	-- tab: extension health extension
	function R.on_health_extension(unit, extension)
		if not records or not records.bound then
			return
		end

		local features, breed = features_of(unit)

		Records_spawn(records, unit, extension, features, false, breed)
	end

	--- For the resync in Healthbars.lua: checks whether a unit is tracked.
	-- param: unit
	-- treturn: bool
	function R.has(unit)
		return records and records.bound and records.by_unit[unit] ~= nil or false
	end

	--- For the resync: tracks a unit that isn't tracked yet, and reads its health at once.
	-- param: unit
	-- treturn: bool whether it was added
	function R.ensure(unit)
		if not records or not records.bound or records.by_unit[unit] then
			return false
		end

		local extension = has_extension(unit, "health_system")

		if not extension then
			return false
		end

		local features, breed = features_of(unit)

		return Records_spawn(records, unit, extension, features, true, breed) ~= nil
	end

	--- For the resync: stops tracking a unit.
	-- param: unit
	function R.drop(unit)
		if records and records.bound then
			Records.drop(records, unit)
		end
	end

	--- The element's update: the attack reports since the last frame, the records, then the fade behind other enemies.
	-- UIHud calls it only while the element is visible.
	-- tab: element
	-- number: dt
	-- number: t
	function R.update(element, dt, t)
		if element ~= R.attached or not cfg.active then
			return
		end

		Sight_set_time(sight, t)
		Records_poll_ring(records, Managers.state.attack_report, t, R.parent)
		Records_update(records, dt, t)

		if cfg.cover_opacity then
			Cover_update(cover, records, dt, t, R.parent, cfg.cover_opacity)
		end
	end

	--- Sets the counters of the last draw to 0.
	local function drew_nothing()
		R.n_drawn = 0
		R.n_texts = 0
		R.n_dps = 0
		R.n_grid_records = 0
		R.n_grid_icons = 0
		R.n_grid_texts = 0
		R.n_grid_glyphs = 0
	end

	--- The element's draw: the bars, texts and status slots, then the rays for the records in view.
	-- Numbered candidates alone still need it, as it counts their numbers down.
	-- tab: element
	-- number: dt
	-- number: t
	-- tab: ui_renderer
	-- tab: render_settings with the start layer that the element has set
	function R.draw(element, dt, t, ui_renderer, render_settings)
		if element ~= R.attached then
			return
		end

		if not cfg.active or dev.sleep or records.n_want == 0 and records.n_numc == 0 then
			return drew_nothing()
		end

		local camera = R.parent:player_camera()

		if not camera then
			return drew_nothing()
		end

		drawing.now = t
		drawing.nearest = not dev.spawn_order

		local drawn = Draw_draw(drawing, records.recs, records.n_recs, camera, ui_renderer, render_settings, dt,
			cfg.text, records.numc, records.n_numc, records.draws_grid and records.n_gdraw > 0)

		Sight_dispatch(sight, drawing.seen, drawing.n_seen, drawing.camera_position, drawing.cx, drawing.cy,
			drawing.cz)
		R.n_drawn = drawn
		R.n_texts = drawing.n_texts
		R.n_dps = drawing.n_dps
		R.n_grid_records = drawing.n_grid_records
		R.n_grid_icons = drawing.n_grid_icons
		R.n_grid_texts = drawing.n_grid_texts
		R.n_grid_glyphs = drawing.n_grid_glyphs
	end

	--- Warns once if a player HUD that should have the element has none.
	-- DMF forgets the registration when the element's creation fails. It isn't registered again, as the error came from
	-- this mod's own element and would come again.
	local function check_hud()
		if R.hud_warned or not mod:is_enabled() then
			return
		end

		local ui_manager = Managers.ui
		local hud = ui_manager and ui_manager:get_hud()

		if not hud or not validate(rawget(hud, "_params")) then
			return
		end

		local attached = R.attached

		if attached and attached._parent == hud then
			return
		end

		R.hud_warned = true
		warning("Healthbars: this HUD has no overhead healthbar element, so there are no healthbars above enemies")
	end

	R.check_hud = check_hud

	--- A spectator HUD gets no bind, so its creation marks the session here.
	local listener = {
		[HUD_CREATED_EVENT] = function()
			check_hud()
			mark_session()

			if R.on_hud_created then
				R.on_hud_created()
			end
		end,
	}

	--- Registers or unregisters the listener for created HUDs, when the mod is enabled or torn down.
	-- Registering also marks the session: enabled while spectating, the mod would keep an old mark until the next HUD.
	-- bool: on
	function R.listen_hud(on)
		local event_manager = Managers.event

		if not event_manager then
			return
		end

		if on and not R.listening then
			event_manager:register(listener, HUD_CREATED_EVENT, HUD_CREATED_EVENT)
			R.listening = true
			mark_session()
		elseif not on and R.listening then
			event_manager:unregister(listener, HUD_CREATED_EVENT)
			R.listening = false
		end
	end

	--- Copies the counters into a table, for the tests.
	-- ?tab: out
	-- treturn: tab out, or a new table
	function R.dev_snapshot(out)
		out = out or {}
		out.attached = R.attached ~= false
		out.attaches = R.n_attaches
		out.detaches = R.n_detaches
		out.bars_drawn = R.n_drawn
		out.texts_drawn = R.n_texts
		out.dps_reports = R.n_dps
		out.grid_records = R.n_grid_records
		out.grid_icons = R.n_grid_icons
		out.grid_texts = R.n_grid_texts
		out.grid_glyphs = R.n_grid_glyphs
		out.frustum_checks = drawing and drawing.n_frustum_checks or 0
		out.frustum_mismatches = drawing and drawing.n_frustum_mismatches or 0
		out.frustum_draw_only = drawing and drawing.n_frustum_draw_only or 0
		out.frustum_engine_only_screen = drawing and drawing.n_frustum_engine_only_screen or 0
		out.frustum_engine_only_near = drawing and drawing.n_frustum_engine_only_near or 0

		local st = records

		out.candidates = st and st.n_cands or 0
		out.records = st and st.n_recs or 0
		out.wanted = st and st.n_want or 0
		out.seed_waiting = st and st.n_seed or 0
		out.watched = st and st.n_watch or 0
		out.pool = st and st.n_pool or 0
		out.entries_created = st and st.n_created or 0
		out.seeds = st and st.n_seeds or 0
		out.probes = st and st.n_probes or 0
		out.reports = st and st.n_reports or 0
		out.ring_ok = st and st.ring_ok or false
		out.ring_skips = st and st.n_ring_skips or 0
		out.boosts = st and st.n_boosts or 0
		out.promotions = st and st.n_promotions or 0
		out.demotions = st and st.n_demotions or 0
		out.releases = st and st.n_releases or 0
		-- The damage numbers. numbers_created counts the pool's own, live and free.
		out.numbers_live = st and st.num_pool.n_live or 0
		out.numbers_created = st and st.num_pool.n_created or 0
		out.numbers_free = st and st.num_pool.n_free or 0
		out.numbered_candidates = st and st.n_numc or 0
		out.numbered_demotions = st and st.n_numbered or 0
		-- The DoT and debuff indicators. The boss bars' polls count in status_polls and status_buffs too.
		out.status_states = st and st.n_states or 0
		out.status_lane = st and st.n_lane or 0
		out.status_ticks = st and st.n_sticks or 0
		out.status_burns = st and st.n_burns or 0
		out.status_repacks = st and st.n_repacks or 0
		out.status_promotions = st and st.n_spromotions or 0
		out.status_windows = st and st.n_swindows or 0
		out.status_only = st and st.n_gonly or 0

		local counters = st and st.Status.counters

		out.status_polls = counters and counters.polls or 0
		out.status_buffs = counters and counters.buffs_scanned or 0

		local si = sight

		out.line_of_sight = si and si.enabled or false
		out.first_rays = si and si.n_first_rays or 0
		out.refresh_rays = si and si.n_refresh_rays or 0
		out.ray_results = si and si.n_results or 0
		out.rays_ignored = si and si.n_ignored or 0

		return out
	end

	return R
end

return Runtime
