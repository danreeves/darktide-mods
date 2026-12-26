-- Path R's runtime: the life of the healthbar HUD element (HudElementHealthbarsOverhead.lua) and
-- what it does per frame. It owns the states of HealthbarsRecords.lua (which enemies are tracked and
-- what their bars show), HealthbarsSight.lua (line of sight), HealthbarsCover.lua (the fade behind
-- other enemies) and HealthbarsDraw.lua (the bars on screen), and connects them to the game:
-- - the element's registration with DMF (`element_settings`), whose validation decides in which
--   HUDs the element exists;
-- - attach and detach, when a HUD creates or destroys the element: the managers of the game
--   session (and on a client the status engine's hot-join mark, which every HUD's creation, the
--   spectator HUD's included, and the mod's enable also set), a fresh line-of-sight context, and a
--   scan of the health system for the enemies that are already there;
-- - intake: the health extension's init hook (Healthbars.lua), the resync's ensure and drop, and the
--   unit_died event the element registers;
-- - per frame: the attack report ring, the records and, while its setting is on, the fade behind other
--   enemies in the element's update; the bars, the damage numbers, the DPS reports, the info labels, the
--   DoT and debuff slots and the rays in its draw;
-- - the settings snapshot, the development knobs and the counters.
--
-- The element forwards to the functions of the runtime table, read at every call, so a harness can
-- swap them. Every entry point returns at once for an element that is not the attached one, so an
-- element whose HUD was not cleaned up does nothing.
--
-- The states are built at the first attach, with the engine functions Healthbars.lua hands over then.
-- Nothing here requires a file. No table, closure or string is created per frame.
--
-- Labels in comments: [src F:n] confirmed in the source, [inferred] follows from the cited code but
-- was not observed. 998ccc2's HealthbarMarker.lua, the last with the world-marker template, is
-- frozen as tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua.

local Runtime = {}

local pairs = pairs
local pcall = pcall
local rawget = rawget

Runtime.CLASS_NAME = "HudElementHealthbarsOverhead"
Runtime.FILENAME = "Healthbars/scripts/mods/Healthbars/HudElementHealthbarsOverhead"
-- The world-marker element's groups in the mission HUD [src hud_elements_player.lua:275-285], so
-- the bars update and draw exactly when world markers do [src ui_hud.lua:387, 433].
Runtime.VISIBILITY_GROUPS = { "alive", "communication_wheel", "player_in_danger_zone" }
-- Game modes without the element: the hubs have no enemies [src game_mode_settings_hub.lua:13;
-- game_mode_settings_prologue_hub.lua:13; game_mode_settings.lua:71-73].
Runtime.EXCLUDED_GAME_MODES = {
	hub = true,
	hub_singleplay = true,
	prologue_hub = true,
}

-- UIManager triggers it after it created a player or spectator HUD [src ui_manager.lua:464-494].
local HUD_CREATED_EVENT = "event_player_hud_created"

local EXCLUDED_GAME_MODES = Runtime.EXCLUDED_GAME_MODES

-- A client's hot-join mark per game session (mark_session, below): its session manager -> the
-- gameplay time of the session's first HUD. Weak keys, so it keeps no ended session's manager alive.
local ANCHORS = setmetatable({}, { __mode = "k" })

-- deps:
--   mod                the Healthbars mod object
--   Records, Sight, Cover, Draw  HealthbarsRecords.lua, HealthbarsSight.lua, HealthbarsCover.lua,
--                      HealthbarsDraw.lua
--   Numbers            HealthbarsNumbers.lua, the damage numbers (the records keep them)
--   HudHealthBarLogic  the game's class (scripts/ui/hud/elements/hud_health_bar_logic)
--   template           the core's table (HealthbarsCore.lua)
--   features_of        function(unit): the unit's breed features (Healthbars.lua), or nil, and its
--                      breed
--   refresh_behavior   function(): brings the mod's Psykhanium flags up to date, before the
--                      settings snapshot reads them (Healthbars.lua's current_psykhanium_behavior)
--   natives            function(): the engine's functions, called once at the first attach:
--                      Gui2_rect, Gui2_bitmap, Gui2_slug_text, Gui_RenderPass, Color_create,
--                      Vector3, Vector3_to_elements, Unit_world_position, Unit_has_node, Unit_node,
--                      Camera_local_position, Camera_local_rotation, Quaternion_forward,
--                      Quaternion_right, Quaternion_up, Camera_vertical_fov, Camera_near_range,
--                      Camera_inside_frustum, Camera_world_to_screen, Actor_unit,
--                      has_extension, game_object_field, RENDER_PASS_LAYER, bor, resolution,
--                      new_array, new_map, Localize, font_data (function(font_type): the font
--                      manager's data for a font, Managers.font:data_by_type), and
--                      status_text_options (function(horizontal, vertical): a status slot's text
--                      options for those alignments, and its style)
--   warning            function(text), optional; mod:warning by default
--   log_error          function(text, callstack), optional; mod:error for the text and mod:info for
--                      the call stack by default
--   los_policy         optional, HealthbarsRecords.lua's line-of-sight policy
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

	-- The settings snapshot (Records.read_settings) and the development knobs, shared with the
	-- records. The knobs live here, so they outlast detach and attach.
	local cfg = {}
	local dev = {
		-- Every seeded candidate becomes a record, and every record keeps its window open.
		force_visible = false,
		-- The draw returns before any camera work.
		sleep = false,
		-- New records start in clear view instead of waiting for their first ray. Only the start
		-- value: a blocked result still fades the bar out.
		los_assume_clear = false,
		-- Every ray result counts as clear, for as long as it is set. The rays still go out, so a
		-- measurement keeps their cost while every bar in view is drawn (the R1 gate).
		los_clear = false,
		-- The draw also asks Camera.inside_frustum for every record and numbered candidate in reach
		-- and counts the ones on which it and the draw's own test disagree, by direction
		-- (HealthbarsDraw.lua).
		frustum_check = false,
		-- Overlapping bars lie on each other in the order in which the enemies appeared, as up to increment 17,
		-- instead of by distance, the nearest on top.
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
		-- Counters, for the harness and the tests: bars, texts and DPS reports drawn, numbered
		-- candidates in view, and records with status slots, their icons, texts and the texts'
		-- characters drawn, in the last draw.
		n_attaches = 0,
		n_detaches = 0,
		-- HUDs whose healthbars an error turned off (R.fail).
		n_failures = 0,
		n_drawn = 0,
		n_texts = 0,
		n_dps = 0,
		n_nc_view = 0,
		n_grid_records = 0,
		n_grid_icons = 0,
		n_grid_texts = 0,
		n_grid_glyphs = 0,
		-- The status engine and the slot layout of the core (HealthbarsCore.lua), for the harnesses
		-- (tests/Healthbars/bench, scripts/bench/healthbars).
		get_status = deps.template.get_status,
	}

	-- Whether a HUD gets the element. UIHud calls it before it requires the element's file, so a
	-- false costs nothing per frame [src ui_hud.lua:249-268]. The player HUD's params have no
	-- renderer name, the spectator HUD's do [src ui_manager.lua:464-494]; the spectator HUD had no
	-- Healthbars world markers either, so spectating shows no bars, as it showed none with them.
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

	-- What Healthbars.lua registers with DMF (mod:register_hud_element). No package: DMF and UIHud
	-- ignore it [src ui_hud.lua:229-269], and the end cap's material is held by Healthbars.lua. No
	-- allowed_game_modes: through DMF that would create an element that never becomes visible
	-- [inferred ui_hud.lua:179-205].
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
			-- R3's DoT and debuff indicators: polled, keeping records visible, and drawn.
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

	-- The status engine's hot-join mark (HealthbarsStatus.lua, its timer model) for this game session:
	-- cleared first, so a host, or a session not yet marked, never keeps an earlier session's (a hub's
	-- gameplay time can be far past a new mission's, gameplay_init_step_timer.lua:28-40); on a client,
	-- the gameplay time of its session's first HUD, read once and kept for the session's later HUDs
	-- (a HUD made after a respawn or for spectating reads no new time). Marked at each bind, at each
	-- HUD's creation (the HUD-created listener below) and when the mod is turned on (R.listen_hud). A
	-- client that joins dead, hogtied or knocked down spawns without a unit [src
	-- player_unit_spawn_manager.lua:169-175; game_mode_coop_complete_objective.lua:524-538], and
	-- without a unit its camera has nothing to follow, so it gets no HUD [src camera_handler.lua:
	-- 443-460; human_gameplay.lua:498-518] until a respawn beacon spawns it hogtied [src
	-- respawn_beacon_extension.lua:120]; its first HUD is then the spectator HUD of its own
	-- hogtied unit [src camera_handler.lua:108-113; human_gameplay.lua:451-518], which has no element
	-- and so no bind, but has the boss bars [src hud_elements_spectator.lua:44-55] whose Time (s)
	-- Healthbars.lua draws. A HUD is made after the player's unit exists, which follows the
	-- game-object sync that carries a hot join's buffs [inferred]. Turned on during a session whose
	-- HUDs all came while it was off, spectating, the mod gets neither a bind nor a HUD's creation,
	-- so its enable marks the session. Without the gameplay timer (a client registers it at its clock
	-- sync, adaptive_clock_handler_client.lua:59-73) the session stays unmarked and the next bind or
	-- HUD tries again.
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

	-- The records start tracking with this game session's managers; a second bind drops what the
	-- first tracked. Then the session's hot-join mark (mark_session).
	local function bind()
		local state = Managers.state
		local session_manager = state and state.game_session
		local is_server = session_manager and session_manager:is_server() or false

		Records.bind(records, is_server, session_manager, state and state.unit_spawner, state and state.attack_report)
		mark_session()
	end

	-- Tracks every unit the health system holds whose health is alive, as Healthbars.lua's resync
	-- does (visit_live_health_units). Records.spawn keeps the enabled breeds and reads each at once,
	-- as the markers that 998ccc2's resync added read theirs when they were created.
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

	-- Reads the settings snapshot again. Called when a setting, the mod's state or the game state
	-- changes, and at attach; never per frame. While the snapshot says inactive (outside the
	-- Psykhanium with "only active in the Psykhanium", or its vanilla-only mode), the records keep
	-- nothing: Records.update does nothing then, so they would not let go of their entries.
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

	local function detach_state()
		Sight.detach(sight)
		Records.wipe(records)
		Draw.detach(drawing)
		R.attached = false
		R.parent = false
		R.n_detaches = R.n_detaches + 1
	end

	-- The element of a new HUD: from its init. Line of sight gets a new context and raycast object,
	-- and every live enemy becomes a candidate.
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
		-- The texts' font, as the logic pass's style names it.
		Draw.attach_text(drawing, font_data and font_data(deps.template.get_text_style().font_type))
		R.refresh_cfg()
		bind()

		local state = Managers.state

		Sight.attach(sight, state and state.game_mode)
		scan()
	end

	-- The element's HUD is destroyed (DMF removes the element, or UIHud destroys it): results of rays
	-- still on their way are ignored, every entry goes back to the pool.
	function R.detach(element)
		if not element or element ~= R.attached then
			return
		end

		detach_state()
	end

	-- The message handler of the element's protected calls: runs where the error happened, so the call
	-- stack is still there.
	local callstack = false

	function R.on_error(err)
		local engine_callstack = Script and Script.callstack

		callstack = engine_callstack and engine_callstack() or false

		return err
	end

	-- After an error: rays still on their way are ignored, and the files' own tables and frame values hold
	-- nothing of the HUD that failed. Only plain writes, which half changed states take too.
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

	-- The element's init, update or draw raised an error: no healthbars above enemies for the rest of this
	-- HUD, and one message. An error can leave any state half changed, so none is used again: the next HUD's
	-- attach builds new ones. Until then the runtime is as before its first attach, which every other entry
	-- point allows for.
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
		-- The message goes through DMF and the game's notification feed, which other mods hook.
		pcall(log_error, "The healthbars above enemies are off until you respawn or start the next mission, because of an error: "
			.. tostring(err), callstack or "no call stack")
		callstack = false
	end

	-- unit_died, which the element registers [src health_extension.lua:232-246;
	-- health_system.lua:71-84]. A plain dispatch inside the kill: two table writes, nothing that can
	-- fail. The death is read at the next update.
	function R.on_unit_died(element, unit)
		if element ~= R.attached then
			return
		end

		local t = records.last_t

		Records.on_unit_died(records, unit, t >= 0 and t or 0)
	end

	-- The health extension's init hook (host and client) [src health_system.lua:47-51]: a new unit.
	-- An entry the unit handle still has is released first, whatever the unit is (Records.spawn).
	function R.on_health_extension(unit, extension)
		if not records or not records.bound then
			return
		end

		local features, breed = features_of(unit)

		Records_spawn(records, unit, extension, features, false, breed)
	end

	-- The resync's adapter (Healthbars.lua): whether a unit is tracked, track it, stop tracking it.
	function R.has(unit)
		return records and records.bound and records.by_unit[unit] ~= nil or false
	end

	function R.ensure(unit)
		if not records or not records.bound or records.by_unit[unit] then
			return false
		end

		local extension = has_extension(unit, "health_system")

		if not extension then
			return false
		end

		local features, breed = features_of(unit)

		-- Read at once, as a marker that 998ccc2's resync added read its unit in on_enter.
		return Records_spawn(records, unit, extension, features, true, breed) ~= nil
	end

	function R.drop(unit)
		if records and records.bound then
			Records.drop(records, unit)
		end
	end

	-- The element's update: the attack reports since the last frame, then the records, then, while its setting
	-- is on, the fade of healthbars behind other enemies. UIHud calls it only while the element is visible
	-- [src ui_hud.lua:387].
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

	-- Nothing drawn: the counters of the last draw are 0.
	local function drew_nothing()
		R.n_drawn = 0
		R.n_texts = 0
		R.n_dps = 0
		R.n_nc_view = 0
		R.n_grid_records = 0
		R.n_grid_icons = 0
		R.n_grid_texts = 0
		R.n_grid_glyphs = 0
	end

	-- The element's draw: the bars, texts and status slots, then the rays for the records in view.
	-- The element has set the render settings' start layer. Nothing to show costs two comparisons;
	-- numbered candidates alone still need the draw, whose projection advances their numbers in view.
	-- The slots are drawn while some record's slot cache draws something.
	function R.draw(element, dt, t, ui_renderer, render_settings)
		if element ~= R.attached then
			return
		end

		if not cfg.active or dev.sleep or records.n_want == 0 and records.n_numc == 0 then
			return drew_nothing()
		end

		-- UIHud keeps the camera [src ui_hud.lua:149-158].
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
		R.n_nc_view = drawing.n_nc_view
		R.n_grid_records = drawing.n_grid_records
		R.n_grid_icons = drawing.n_grid_icons
		R.n_grid_texts = drawing.n_grid_texts
		R.n_grid_glyphs = drawing.n_grid_glyphs
	end

	-- The HUD-created check. If a player HUD that should have the element has none attached (its
	-- creation failed, and DMF then forgets the registration [src custom_hud_elements.lua:218-232,
	-- 244-260]), it says so once. It does not register again: the error came from this mod's own
	-- element and would come again.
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

	-- At every HUD's creation, the player's or the spectator's: the check, and the game session's
	-- hot-join mark (mark_session), which a spectator HUD gets no bind for.
	local listener = {
		[HUD_CREATED_EVENT] = function()
			check_hud()
			mark_session()
		end,
	}

	-- Registers or unregisters the HUD-created listener (teardown unregisters it). Registering, at the
	-- mod's enable, also marks the game session (mark_session): turned on while spectating, the mod
	-- would otherwise keep an earlier session's mark until the next HUD.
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

	-- Copies the counters into `out` (a table of the caller's), for the harness.
	function R.dev_snapshot(out)
		out = out or {}
		out.attached = R.attached ~= false
		out.attaches = R.n_attaches
		out.detaches = R.n_detaches
		out.bars_drawn = R.n_drawn
		out.texts_drawn = R.n_texts
		out.dps_reports = R.n_dps
		out.numbered_in_view = R.n_nc_view
		-- The status slots of the last draw: records with slots drawn, their icons, their texts and
		-- the texts' characters.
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
		-- The damage numbers: live (drawn or frozen), the pool's own (free and live) and its free ones;
		-- the numbered candidates now and the demotions that made one.
		out.numbers_live = st and st.num_pool.n_live or 0
		out.numbers_created = st and st.num_pool.n_created or 0
		out.numbers_free = st and st.num_pool.n_free or 0
		out.numbered_candidates = st and st.n_numc or 0
		out.numbered_demotions = st and st.n_numbered or 0
		-- The DoT and debuff indicators: states made, the poll lane now, due ticks, burns, slot writes,
		-- promotions and windows a poll made, records kept visible through an active indicator alone
		-- (no hit since the entry came, in view or not); the status engine's polls and the buffs they
		-- read (Path R and the boss bars share the engine's counters).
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
