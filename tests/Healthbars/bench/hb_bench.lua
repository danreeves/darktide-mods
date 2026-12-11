-- Healthbars benchmark harness for the running game. Development only: nothing here ships with
-- the mod. tests/Healthbars/bench/README.md describes the protocol.
--
-- It runs through LuaExec's dt-cli as the body of a function that receives one command table;
-- hb-bench.sh does the wrapping:
--
--   return (function(...) <this file> end)({ op = "status" })
--
-- State lives in LuaExec's persistent table, so it survives between execs (not game restarts).
-- The harness swaps class fields directly instead of using DMF hooks, which allocate on every
-- call and can't be removed. A swapped field is restored only while it still holds the
-- harness's own wrapper. Run { op = "remove" } before any mod reload.

local cmd = ... or {}
local op = cmd.op or "status"

local LuaExec = get_mod("LuaExec")
local store = LuaExec:persistent_table("healthbars_bench")
local B = store.state

if not B then
	B = {
		swaps = {},
		units = {},
		settings_backup = {},
		saved_max_distance = setmetatable({}, { __mode = "k" }),
		fn_wrappers = {},
		fn_orig_of = {},
		acc = {},
		results = {},
	}
	store.state = B
end

local HB_TYPE = "custom_healthbar"

-- Per-frame values. Times are in ms (Application.time_since_query), memory in KB.
local PROBES = {
	"upd", -- HudElementWorldMarkers.update, inclusive (contains calc)
	"calc", -- HudElementWorldMarkers._calculate_markers, inclusive (contains fn)
	"fn", -- Healthbars marker update functions, summed
	"fn_calls", -- number of Healthbars marker updates
	"drw", -- HudElementWorldMarkers._draw_markers, inclusive
	"boss", -- HudElementBossHealth.update + draw, inclusive
	"atk", -- AttackReportManager.add_attack_result, inclusive
	"kb", -- Lua memory allocated inside upd and drw (GC steps can make it negative)
	"gc_ms", -- Profiler.lua_stats() GC time of the frame, if the engine provides it
	"frame_ms", -- frame time, from the dt the HUD passes to the world-marker update
}

local acc = B.acc

for i = 1, #PROBES do
	acc[PROBES[i]] = acc[PROBES[i]] or 0
end

local QPC = Application.query_performance_counter
local SINCE = Application.time_since_query
local lua_stats = rawget(_G, "Profiler") and Profiler.lua_stats

local function world_markers()
	local ui_manager = Managers.ui
	local hud = ui_manager and ui_manager:get_hud()

	return hud and hud:element("HudElementWorldMarkers")
end

local function healthbar_markers(element)
	local by_type = element and element._markers_by_type

	return by_type and by_type[HB_TYPE]
end

-- ---------------------------------------------------------------------------------------------
-- Frame driver: commits the previous frame, advances the measurement plan, applies the knobs.
-- Rebuilt on every exec; the installed wrappers call it through B.impl.
-- ---------------------------------------------------------------------------------------------

local function reset_acc()
	for i = 1, #PROBES do
		acc[PROBES[i]] = 0
	end
end

local function marker_counts(element)
	local markers = healthbar_markers(element)
	local alive, drawn, visible = 0, 0, 0

	if markers then
		alive = #markers

		for i = 1, alive do
			local marker = markers[i]

			if marker.draw then
				drawn = drawn + 1

				local widget = marker.widget

				if widget and widget.visible ~= false and (widget.alpha_multiplier or 1) > 0 then
					visible = visible + 1
				end
			end
		end
	end

	return alive, drawn, visible
end

local function restore_max_distance()
	for template, value in pairs(B.saved_max_distance) do
		if template.max_distance == -1 then
			template.max_distance = value ~= false and value or nil
		end

		B.saved_max_distance[template] = nil
	end
end

local function set_healthbars_enabled(enabled)
	local healthbars = get_mod("Healthbars")

	if healthbars and healthbars:is_enabled() ~= enabled then
		get_mod("DMF").mod_state_changed("Healthbars", enabled)
		B.healthbars_toggled = not enabled
	end
end

local function apply_condition(condition)
	set_healthbars_enabled(condition.enabled ~= false)

	B.knob_sleep = condition.sleep == true
	B.knob_visible = condition.visible == true

	if not B.knob_sleep then
		restore_max_distance()
	end
end

local function apply_knobs(element)
	if not (B.knob_sleep or B.knob_visible) then
		return
	end

	local markers = healthbar_markers(element)

	if not markers then
		return
	end

	for i = 1, #markers do
		local marker = markers[i]

		if B.knob_sleep then
			local template = marker.template

			if template.max_distance ~= -1 then
				B.saved_max_distance[template] = template.max_distance or false
				template.max_distance = -1
			end
		end

		if B.knob_visible then
			local content = marker.widget and marker.widget.content

			if content and (content.visibility_delay or 0) < 1 then
				content.visibility_delay = 1
			end
		end
	end
end

local function record_frame(run)
	local block = run.current
	local index = run.index

	for p = 1, #PROBES do
		block.data[p][index] = acc[PROBES[p]]
	end

	run.index = index + 1
end

local function start_block(run, element)
	local block = run.plan[run.block_index]

	run.current = block

	local ok, err = pcall(apply_condition, block)

	if not ok then
		run.done = true
		run.error = "applying block " .. tostring(run.block_index) .. ": " .. tostring(err)

		return
	end

	run.phase = "drop"
	run.left = run.drop
end

local function advance(run, element)
	if run.phase == "drop" then
		run.left = run.left - 1

		if run.left <= 0 then
			local alive = marker_counts(element)

			run.current.markers_at_start = alive
			run.phase = "record"
			run.index = 1
		end
	elseif run.phase == "record" and run.index > run.frames then
		local current = run.current
		local alive, drawn, visible = marker_counts(element)

		current.markers_at_end, current.drawn_at_end, current.visible_at_end = alive, drawn, visible
		B.results[#B.results + 1] = current
		run.current = nil
		run.block_index = run.block_index + 1

		if run.block_index > #run.plan then
			run.done = true

			pcall(apply_condition, run.final or {})
		else
			start_block(run, element)
		end
	elseif run.phase == "start" then
		start_block(run, element)
	end
end

-- `dt` is the HUD's frame time, which ends the frame being committed. The engine's
-- query_performance_counter handles can't time this: they are slots that don't outlive a frame
-- (a handle kept to a later frame reads 0 or -1).
local function frame_boundary(element, dt)
	local seen = B.frame_seen

	B.frame_seen = true

	if seen then
		acc.frame_ms = (dt or 0) * 1000

		if lua_stats then
			local _, _, _, _, gc_ms = lua_stats()

			acc.gc_ms = gc_ms or 0
		end

		local run = B.run

		if run and not run.done and run.phase == "record" and run.index <= run.frames then
			record_frame(run)
		end
	end

	reset_acc()

	local run = B.run

	if run and not run.done then
		advance(run, element)
	end

	apply_knobs(element)
end

B.impl = { frame_boundary = frame_boundary }

-- ---------------------------------------------------------------------------------------------
-- Swaps
-- ---------------------------------------------------------------------------------------------

local function find_swap(owner, key)
	for i = 1, #B.swaps do
		local swap = B.swaps[i]

		if swap.owner == owner and swap.key == key then
			return swap, i
		end
	end
end

local function install_swap(owner, label, key, make_wrapper)
	if type(owner) ~= "table" or type(owner[key]) ~= "function" then
		return label .. "." .. key .. ": not found"
	end

	local existing = find_swap(owner, key)

	if existing then
		if owner[key] == existing.wrapper then
			return label .. "." .. key .. ": already installed"
		end

		return label .. "." .. key .. ": replaced by someone else since the last install; run remove first"
	end

	local original = owner[key]
	local wrapper = make_wrapper(original)

	owner[key] = wrapper
	B.swaps[#B.swaps + 1] = { owner = owner, label = label, key = key, original = original, wrapper = wrapper }

	return label .. "." .. key .. ": installed"
end

local function wrap_template(template)
	local current = template and template.update_function

	if type(current) ~= "function" or B.fn_orig_of[current] then
		return false
	end

	local wrapper = B.fn_wrappers[current]

	if not wrapper then
		local original = current

		wrapper = function(parent, ui_renderer, widget, marker, marker_template, dt, t)
			local h = QPC()

			original(parent, ui_renderer, widget, marker, marker_template, dt, t)

			acc.fn = acc.fn + SINCE(h)
			acc.fn_calls = acc.fn_calls + 1
		end

		B.fn_wrappers[current] = wrapper
		B.fn_orig_of[wrapper] = current
	end

	template.update_function = wrapper

	return true
end

local function unwrap_template(template)
	local original = template and B.fn_orig_of[template.update_function]

	if original then
		template.update_function = original

		return true
	end

	return false
end

local function install()
	local report = {}
	local WM = CLASS.HudElementWorldMarkers

	report[#report + 1] = install_swap(WM, "HudElementWorldMarkers", "update", function(original)
		return function(self, dt, t, ui_renderer, render_settings, input_service)
			B.impl.frame_boundary(self, dt)

			local h = QPC()
			local kb = collectgarbage("count")

			original(self, dt, t, ui_renderer, render_settings, input_service)

			kb = collectgarbage("count") - kb
			acc.upd = acc.upd + SINCE(h)
			acc.kb = acc.kb + kb
		end
	end)

	report[#report + 1] = install_swap(WM, "HudElementWorldMarkers", "_calculate_markers", function(original)
		return function(self, dt, t, input_service, ui_renderer, render_settings)
			local h = QPC()

			original(self, dt, t, input_service, ui_renderer, render_settings)

			acc.calc = acc.calc + SINCE(h)
		end
	end)

	report[#report + 1] = install_swap(WM, "HudElementWorldMarkers", "_draw_markers", function(original)
		return function(self, dt, t, input_service, ui_renderer, render_settings)
			local h = QPC()
			local kb = collectgarbage("count")

			original(self, dt, t, input_service, ui_renderer, render_settings)

			kb = collectgarbage("count") - kb
			acc.drw = acc.drw + SINCE(h)
			acc.kb = acc.kb + kb
		end
	end)

	local boss = CLASS.HudElementBossHealth

	for _, key in ipairs({ "update", "draw" }) do
		report[#report + 1] = install_swap(boss, "HudElementBossHealth", key, function(original)
			return function(self, dt, t, ui_renderer, render_settings, input_service)
				local h = QPC()

				original(self, dt, t, ui_renderer, render_settings, input_service)

				acc.boss = acc.boss + SINCE(h)
			end
		end)
	end

	-- Attack reports are timed on the manager instance, not its class: Healthbars registers and
	-- switches its attack-report hook at runtime, and DMF finds that hook by the class field's
	-- current value (dmf/scripts/mods/dmf/modules/core/hooks.lua:397). Every call goes through
	-- the instance (scripts/utilities/attack/attack.lua:396, attack_report_manager.lua:157), and
	-- the wrapper reads the class field on each call, so later DMF hooks are timed too.
	local attack_report = Managers.state and Managers.state.attack_report
	local attack_report_class = CLASS.AttackReportManager

	if type(attack_report) ~= "table" or type(attack_report_class) ~= "table" then
		report[#report + 1] = "AttackReportManager instance: not found"
	elseif find_swap(attack_report, "add_attack_result") then
		report[#report + 1] = "AttackReportManager instance.add_attack_result: already installed"
	else
		local wrapper = function(self, damage_profile, attacked_unit, attacking_unit, attack_direction,
			hit_world_position, hit_weakspot, damage, attack_result, attack_type, damage_efficiency, is_critical_strike)
			local h = QPC()

			attack_report_class.add_attack_result(self, damage_profile, attacked_unit, attacking_unit, attack_direction,
				hit_world_position, hit_weakspot, damage, attack_result, attack_type, damage_efficiency,
				is_critical_strike)

			acc.atk = acc.atk + SINCE(h)
		end

		rawset(attack_report, "add_attack_result", wrapper)
		B.swaps[#B.swaps + 1] = {
			owner = attack_report,
			label = "AttackReportManager instance",
			key = "add_attack_result",
			wrapper = wrapper,
			instance_field = true,
		}
		report[#report + 1] = "AttackReportManager instance.add_attack_result: installed"
	end

	return report
end

-- Times every Healthbars marker update (probe "fn"). Each wrapped call costs about one
-- `qpc_mark_and_read_us` from probe, which lands in "upd" and "calc", so measure the
-- acceptance numbers without it and use it only to split "calc" into its parts.
-- Each marker keeps its own copy of the template, so the copies of live markers are wrapped
-- one by one; markers created later copy the wrapped master template.
local function wrap_fn()
	local element = world_markers()
	local templates = element and element._marker_templates
	local wrapped = 0

	if templates and wrap_template(templates[HB_TYPE]) then
		wrapped = wrapped + 1
	end

	local markers = healthbar_markers(element)

	for i = 1, markers and #markers or 0 do
		if wrap_template(markers[i].template) then
			wrapped = wrapped + 1
		end
	end

	return { wrapped = wrapped }
end

local function unwrap_fn()
	local element = world_markers()
	local templates = element and element._marker_templates
	local unwrapped = (templates and unwrap_template(templates[HB_TYPE])) and 1 or 0
	local markers = healthbar_markers(element)

	for i = 1, markers and #markers or 0 do
		if unwrap_template(markers[i].template) then
			unwrapped = unwrapped + 1
		end
	end

	return { unwrapped = unwrapped }
end

local function remove()
	local report = {}

	if B.run and not B.run.done then
		B.run.done = true
		B.run.error = "stopped by remove"
	end

	B.knob_sleep, B.knob_visible = false, false
	restore_max_distance()

	-- The swaps go first: turning Healthbars back on syncs its hooks, which DMF finds by the
	-- swapped fields' values.
	for i = #B.swaps, 1, -1 do
		local swap = B.swaps[i]
		local current = swap.instance_field and rawget(swap.owner, swap.key) or swap.owner[swap.key]

		if current == swap.wrapper then
			if swap.instance_field then
				rawset(swap.owner, swap.key, nil)
			else
				swap.owner[swap.key] = swap.original
			end

			report[#report + 1] = swap.label .. "." .. swap.key .. ": restored"
		else
			report[#report + 1] = swap.label .. "." .. swap.key .. ": NOT restored, someone replaced it"
		end

		B.swaps[i] = nil
	end

	if B.healthbars_toggled then
		set_healthbars_enabled(true)
	end

	report[#report + 1] = "Healthbars update functions unwrapped: " .. unwrap_fn().unwrapped
	B.fn_wrappers, B.fn_orig_of = {}, {}
	B.frame_seen = nil

	return report
end

-- ---------------------------------------------------------------------------------------------
-- Statistics
-- ---------------------------------------------------------------------------------------------

local function summarize(series, n, scale)
	local sorted, sum, max = {}, 0, -math.huge

	for i = 1, n do
		local v = series[i] * scale

		sorted[i] = v
		sum = sum + v

		if v > max then
			max = v
		end
	end

	table.sort(sorted)

	local function pct(p)
		return sorted[math.max(1, math.ceil(p * n))]
	end

	return {
		mean = sum / n,
		median = pct(0.5),
		p95 = pct(0.95),
		p99 = pct(0.99),
		max = max,
	}
end

local SCALE = {
	upd = 1000, calc = 1000, fn = 1000, drw = 1000, boss = 1000, atk = 1000, -- ms to µs
	fn_calls = 1, kb = 1, gc_ms = 1, frame_ms = 1,
}

local function block_summary(block)
	local n = #block.data[1]
	local by_name = {}

	for p = 1, #PROBES do
		by_name[PROBES[p]] = block.data[p]
	end

	local total, calc_excl = {}, {}

	for i = 1, n do
		total[i] = by_name.upd[i] + by_name.drw[i] + by_name.boss[i] + by_name.atk[i]
		calc_excl[i] = by_name.calc[i] - by_name.fn[i]
	end

	local stats = {
		total_us = summarize(total, n, 1000),
		calc_excl_us = summarize(calc_excl, n, 1000),
	}

	for p = 1, #PROBES do
		local name = PROBES[p]

		stats[name] = summarize(by_name[name], n, SCALE[name])
	end

	return {
		label = block.label,
		frames = n,
		markers_at_start = block.markers_at_start,
		markers_at_end = block.markers_at_end,
		drawn_at_end = block.drawn_at_end,
		visible_at_end = block.visible_at_end,
		stats = stats,
	}
end

local function results()
	local blocks, by_label = {}, {}

	for i = 1, #B.results do
		local summary = block_summary(B.results[i])

		blocks[i] = summary

		local list = by_label[summary.label] or {}

		by_label[summary.label] = list
		list[#list + 1] = summary.stats.total_us
	end

	-- Mean and standard error of the block means and medians, per label.
	local conditions = {}

	for label, list in pairs(by_label) do
		local n, sum_mean, sum_median = #list, 0, 0

		for i = 1, n do
			sum_mean = sum_mean + list[i].mean
			sum_median = sum_median + list[i].median
		end

		local mean = sum_mean / n
		local var = 0

		for i = 1, n do
			var = var + (list[i].mean - mean) ^ 2
		end

		conditions[label] = {
			blocks = n,
			total_us_mean = mean,
			total_us_median_of_medians = sum_median / n,
			total_us_stderr = n > 1 and math.sqrt(var / (n - 1) / n) or nil,
		}
	end

	return { blocks = blocks, conditions = conditions, run = B.run and {
		done = B.run.done, error = B.run.error, block_index = B.run.block_index, blocks = #B.run.plan,
	} or nil }
end

-- ---------------------------------------------------------------------------------------------
-- Scene: passive enemies on a grid in front of the camera (host only, e.g. the Psykhanium)
-- ---------------------------------------------------------------------------------------------

local function gameplay_time()
	return Managers.time:time("gameplay")
end

local function spawn(options)
	local game_session = Managers.state.game_session

	if not (game_session and game_session:is_server()) then
		return { error = "spawning needs the host (the Psykhanium)" }
	end

	local NavQueries = require("scripts/utilities/nav_queries")
	local player = Managers.player:local_player(1)
	local camera_manager = Managers.state.camera
	local viewport_name = player.viewport_name
	local camera_position = camera_manager:camera_position(viewport_name)
	local camera_rotation = camera_manager:camera_rotation(viewport_name)
	local forward = Quaternion.forward(camera_rotation)

	forward = Vector3.normalize(Vector3(forward.x, forward.y, 0))

	local right = Vector3(forward.y, -forward.x, 0)
	local facing = Quaternion.look(-forward, Vector3.up())
	local count = options.count or 80
	local breed = options.breed or "renegade_berzerker"
	local spacing = options.spacing or 1.5
	local near, far = options.min_distance or 10, options.max_distance or 20
	local rows = math.max(1, math.floor((far - near) / spacing) + 1)
	local columns = math.ceil(count / rows)
	local side_id = Managers.state.extension:system("side_system"):get_side_from_name("villains").side_id
	local nav_world = Managers.state.nav_mesh:nav_world()
	local spawn_manager = Managers.state.minion_spawn
	local queued, skipped = 0, 0

	if not B.on_spawned then
		B.on_spawned = function(unit)
			local perception = ScriptUnit.has_extension(unit, "perception_system")

			if perception and perception.set_perception_disabled then
				perception:set_perception_disabled(true)
			end

			B.units[#B.units + 1] = unit
		end
	end

	for i = 0, count - 1 do
		local row, column = i % rows, math.floor(i / rows)
		local offset = (column - (columns - 1) / 2) * spacing
		local position = camera_position + forward * (near + row * spacing) + right * offset
		local on_mesh = NavQueries.position_on_mesh(nav_world, position, 5, 5)

		if on_mesh then
			local entry = spawn_manager:queue_minion_to_spawn(breed, on_mesh, facing, side_id)

			entry.optional_aggro_state = "passive"
			entry.optional_on_spawned = B.on_spawned
			queued = queued + 1
		else
			skipped = skipped + 1
		end
	end

	return { queued = queued, skipped_off_navmesh = skipped, breed = breed, rows = rows, columns = columns }
end

local function despawn()
	local spawn_manager = Managers.state.minion_spawn
	local despawned = 0

	for i = #B.units, 1, -1 do
		local unit = B.units[i]

		if ALIVE[unit] then
			spawn_manager:despawn_minion(unit)
			despawned = despawned + 1
		end

		B.units[i] = nil
	end

	return { despawned = despawned }
end

-- The boss HUD ignores boss encounters in the Psykhanium (game mode "shooting_range",
-- scripts/ui/hud/elements/boss_health/hud_element_boss_health.lua:91). To test boss health bar
-- indicators there, the harness starts the encounters itself, with the game mode name hidden
-- from that check for the duration of the call only.
local function boss_bars(show)
	local ui_manager = Managers.ui
	local hud = ui_manager and ui_manager:get_hud()
	local element = hud and hud:element("HudElementBossHealth")

	if not element then
		return { error = "no boss health HUD element" }
	end

	local game_mode = Managers.state.game_mode
	local own = rawget(game_mode, "game_mode_name")
	local changed = 0

	if show then
		rawset(game_mode, "game_mode_name", function()
			return "healthbars_bench"
		end)
	end

	local ok, err = pcall(function()
		for i = 1, #B.units do
			local unit = B.units[i]
			local boss_extension = HEALTH_ALIVE[unit] and ScriptUnit.has_extension(unit, "boss_system")

			if boss_extension then
				if show then
					element:event_boss_encounter_start(unit, boss_extension)
				else
					element:event_boss_encounter_end(unit, boss_extension)
				end

				changed = changed + 1
			end
		end
	end)

	rawset(game_mode, "game_mode_name", own)

	if not ok then
		return { error = tostring(err) }
	end

	return { [show and "shown" or "hidden"] = changed }
end

local function enemies_loop(start)
	local system = Managers.state.extension:system("scripted_scenario_system")

	if start then
		system:start_parallel_scenario("shooting_range", "enemies_loop", gameplay_time())
	else
		system:stop_parallel_scenario("shooting_range", "enemies_loop", gameplay_time())
	end

	return { enemies_loop = start and "started" or "stopped" }
end

-- ---------------------------------------------------------------------------------------------
-- Settings: changed with notification, every first old value kept for settings_restore
-- ---------------------------------------------------------------------------------------------

local function settings_apply(values)
	local healthbars = get_mod("Healthbars")
	local changed = {}

	for id, value in pairs(values or {}) do
		if B.settings_backup[id] == nil then
			local old = healthbars:get(id)

			B.settings_backup[id] = { value = old }
		end

		healthbars:set(id, value, true)
		changed[#changed + 1] = id
	end

	table.sort(changed)

	return { changed = changed }
end

local function settings_restore()
	local healthbars = get_mod("Healthbars")
	local restored = {}

	for id, entry in pairs(B.settings_backup) do
		healthbars:set(id, entry.value, true)
		restored[#restored + 1] = id
		B.settings_backup[id] = nil
	end

	table.sort(restored)

	return { restored = restored }
end

-- ---------------------------------------------------------------------------------------------
-- Engine call costs and the 1-px floor (row R-00 of the regression tests): the unit costs of a
-- HUD element that draws healthbars with Gui2 itself instead of through world markers.
-- ---------------------------------------------------------------------------------------------

-- Each timed loop makes CALL_COST_CALLS calls inside the exec's one frame. All loops run
-- CALL_COST_ROUNDS times, interleaved, and the median round counts. The median of an empty
-- loop of the same length is subtracted, so a value is one call plus its Lua glue, in µs.
local CALL_COST_CALLS = 2000
local CALL_COST_ROUNDS = 3
local CAP_MATERIAL = "content/ui/materials/bars/simple/end"
local HEALTH_BAR_LOGIC = "scripts/ui/hud/elements/hud_health_bar_logic"

-- A copy of template.bar_settings in Healthbars/scripts/mods/Healthbars/HealthbarMarker.lua.
local BAR_SETTINGS = {
	animate_on_health_increase = true,
	bar_spacing = 2,
	duration_health_ghost = 0.2,
	health_animation_threshold = 0.1,
	alpha_fade_delay = 0.3,
	duration_health = 0.5,
	alpha_fade_min_value = 50,
	alpha_fade_duration = 0.4,
}

local function median_of(values, n)
	table.sort(values)

	return values[math.floor((n + 1) / 2)]
end

local function round_us(value)
	return math.floor(value * 1000 + 0.5) / 1000
end

-- Healthbars draws enemies, so the unit calls time a minion: its head node, and the "damage"
-- field of its game object that a client's health getters read
-- (scripts/extension_systems/health/husk_health_extension.lua:57-59).
local function is_probe_minion(unit)
	if not (ALIVE[unit] and HEALTH_ALIVE[unit]) then
		return false
	end

	local unit_data = ScriptUnit.has_extension(unit, "unit_data_system")
	local breed = unit_data and unit_data:breed()

	return breed ~= nil and breed.breed_type == "minion"
end

-- The harness's own enemies first, then any live minion.
local function find_probe_minion()
	for i = 1, #B.units do
		if is_probe_minion(B.units[i]) then
			return B.units[i]
		end
	end

	for unit in pairs(HEALTH_ALIVE) do
		if is_probe_minion(unit) then
			return unit
		end
	end
end

local function call_costs()
	if B.run and not B.run.done then
		return { error = "a run is in progress: the timed loops would stall one of its frames" }
	end

	local ui_manager = Managers.ui
	local hud = ui_manager and ui_manager:get_hud()
	local ui_renderer = hud and hud:ui_renderer()
	local gui = ui_renderer and ui_renderer.gui

	if not gui then
		return { error = "no HUD renderer" }
	end

	local n = CALL_COST_CALLS
	local names, loops, skipped = {}, {}, {}

	local function add(name, loop)
		names[#names + 1] = name
		loops[#loops + 1] = loop
	end

	local Vector3_new, to_elements = Vector3, Vector3.to_elements
	local Color_create = Color.create
	local Gui2_rect, Gui2_bitmap = Gui2.rect, Gui2.bitmap

	-- On screen: a 1-px rect and an end cap in the top left corner at full alpha. Off screen: far
	-- outside the view at alpha 0. Both option tables have the keys that UIRenderer.draw_rect
	-- passes (scripts/managers/ui/ui_renderer.lua:832-890).
	local on_position, off_position, size = Vector3(0, 0, 999), Vector3(-10000, -10000, 0), Vector3(1, 1, 0)
	local on_options = { color = Color_create(255, 255, 0, 255), snap_pixel_positions = false }
	local off_options = { color = Color_create(0, 0, 0, 0), snap_pixel_positions = false }

	add("empty", function()
		for _ = 1, n do
		end
	end)
	add("vector3", function()
		for _ = 1, n do
			local _ = Vector3_new(1, 2, 3)
		end
	end)
	add("color_create", function()
		for _ = 1, n do
			local _ = Color_create(255, 1, 2, 3)
		end
	end)
	add("rect_on", function()
		for _ = 1, n do
			Gui2_rect(gui, on_position, size, on_options)
		end
	end)
	add("rect_off_alpha0", function()
		for _ = 1, n do
			Gui2_rect(gui, off_position, size, off_options)
		end
	end)
	add("bitmap_on", function()
		for _ = 1, n do
			Gui2_bitmap(gui, CAP_MATERIAL, 0, on_position, size, on_options)
		end
	end)
	add("bitmap_off_alpha0", function()
		for _ = 1, n do
			Gui2_bitmap(gui, CAP_MATERIAL, 0, off_position, size, off_options)
		end
	end)

	local unit = find_probe_minion()
	local anchor

	if unit then
		local world_position, has_extension = Unit.world_position, ScriptUnit.has_extension
		local node = Unit.has_node(unit, "j_head") and Unit.node(unit, "j_head") or 1

		anchor = world_position(unit, node)

		add("world_position_to_elements", function()
			for _ = 1, n do
				local _, _, _ = to_elements(world_position(unit, node))
			end
		end)
		add("has_extension", function()
			for _ = 1, n do
				local _ = has_extension(unit, "health_system")
			end
		end)

		local unit_spawner = Managers.state.unit_spawner
		local game_object_id = unit_spawner and unit_spawner:game_object_id(unit)
		local game_session_manager = Managers.state.game_session
		local game_session = game_session_manager and game_session_manager:game_session()

		if game_object_id and game_session then
			local game_object_field = GameSession.game_object_field

			add("game_object_field", function()
				for _ = 1, n do
					local _ = game_object_field(game_session, game_object_id, "damage")
				end
			end)
		else
			skipped.game_object_field = "no game object or game session"
		end
	else
		skipped.world_position_to_elements = "no live minion"
		skipped.has_extension = "no live minion"
		skipped.game_object_field = "no live minion"
	end

	local camera = hud:player_camera()

	if camera then
		local world_to_screen, inside_frustum = Camera.world_to_screen, Camera.inside_frustum
		local local_rotation, quaternion_to_elements = Camera.local_rotation, Quaternion.to_elements
		local position = anchor or Vector3(0, 0, 0)

		add("world_to_screen", function()
			for _ = 1, n do
				local _ = world_to_screen(camera, position)
			end
		end)
		add("world_to_screen_to_elements", function()
			for _ = 1, n do
				local _, _ = to_elements(world_to_screen(camera, position))
			end
		end)
		add("inside_frustum", function()
			for _ = 1, n do
				local _ = inside_frustum(camera, position)
			end
		end)
		add("rotation_to_elements", function()
			for _ = 1, n do
				local _, _, _, _ = quaternion_to_elements(local_rotation(camera))
			end
		end)
	else
		skipped.world_to_screen = "no player camera"
		skipped.world_to_screen_to_elements = "no player camera"
		skipped.inside_frustum = "no player camera"
		skipped.rotation_to_elements = "no player camera"
	end

	-- The bar logic of a marker whose health doesn't change. The first update skips the
	-- animations, so the bar is settled (scripts/ui/hud/elements/hud_health_bar_logic.lua:32, 77-88).
	local logic = require(HEALTH_BAR_LOGIC):new(BAR_SETTINGS)
	local t = Managers.time:time("gameplay")

	logic:update(0.016, t, 0.5)
	logic:update(0.016, t, 0.5)

	add("hhbl_update_idle", function()
		for _ = 1, n do
			logic:update(0.016, t, 0.5)
		end
	end)

	local samples = {}

	for i = 1, #loops do
		samples[i] = {}
	end

	-- A loop leaves up to 2,000 temporary vectors or quaternions. They are freed after each loop,
	-- the way the game frees them inside long loops
	-- (scripts/extension_systems/cover/utilities/cover_slots.lua:47, 93), so the three rounds
	-- never hold more than one loop's worth at a time. The setup's vectors come before the mark
	-- and stay valid.
	local temp_bytes = Script.temp_byte_count()

	for round = 1, CALL_COST_ROUNDS do
		for i = 1, #loops do
			local h = QPC()

			loops[i]()

			samples[i][round] = SINCE(h)

			Script.set_temp_byte_count(temp_bytes)
		end
	end

	local empty_ms = median_of(samples[1], CALL_COST_ROUNDS)
	local us = {}

	for i = 2, #loops do
		us[names[i]] = round_us((median_of(samples[i], CALL_COST_ROUNDS) - empty_ms) * 1000 / n)
	end

	local kb = collectgarbage("count")

	for _ = 1, n do
		logic:update(0.016, t, 0.5)
	end

	-- Read before the reply table exists, which would count otherwise.
	kb = collectgarbage("count") - kb

	return {
		calls = n,
		rounds = CALL_COST_ROUNDS,
		empty_us = empty_ms * 1000 / n,
		us = us,
		hhbl_update_idle_bytes = kb * 1024 / n,
		skipped = skipped,
	}
end

-- Gui.scale_vector3 is what UIRenderer scales positions and sizes with
-- (scripts/managers/ui/ui_renderer.lua:837-838). The input has x and y below one pixel at both
-- scales and a z that shows whether the engine scales the layer.
local function scale_floor()
	local hud_scale = require("scripts/utilities/ui/hud").hud_scale()

	local function scaled(scale)
		local x, y, z = Vector3.to_elements(Gui.scale_vector3(Vector3(0.3, 0.3, 7), scale))

		return { x, y, z }
	end

	return {
		input = { 0.3, 0.3, 7 },
		hud_scale = hud_scale,
		at_hud_scale = scaled(hud_scale),
		at_1 = scaled(1),
	}
end

local function protected(fn)
	local ok, value = pcall(fn)

	return ok and value or { error = tostring(value) }
end

-- ---------------------------------------------------------------------------------------------
-- Environment probe and status
-- ---------------------------------------------------------------------------------------------

local function probe()
	local h = QPC()
	local reads, previous, resolution = 10000, 0, math.huge

	for _ = 1, reads do
		local elapsed = SINCE(h)
		local step = elapsed - previous

		if step > 0 and step < resolution then
			resolution = step
		end

		previous = elapsed
	end

	local pair_h = QPC()

	for _ = 1, reads do
		local inner = QPC()

		SINCE(inner)
	end

	local pair_ms = SINCE(pair_h) / reads
	local stats = lua_stats and { lua_stats() } or nil
	local game_mode = Managers.state.game_mode
	local element = world_markers()
	local by_type = {}

	if element and element._markers_by_type then
		for marker_type, markers in pairs(element._markers_by_type) do
			by_type[marker_type] = #markers
		end
	end

	local throttle = get_mod("UIThrottle")
	local game_session = Managers.state.game_session
	local hud = Managers.ui and Managers.ui:get_hud()
	local ui_renderer = hud and hud:ui_renderer()

	return {
		call_costs = protected(call_costs),
		scale_floor = protected(scale_floor),
		hud_render_pass = ui_renderer and {
			render_pass_flag = tostring(ui_renderer.render_pass_flag),
			base_render_pass = tostring(ui_renderer.base_render_pass),
		} or nil,
		jit_version = jit and jit.version,
		jit_on = jit and (jit.status()),
		jit_profile = (pcall(require, "jit.profile")),
		qpc_handle_type = type(h),
		qpc_resolution_us = resolution < math.huge and resolution * 1000 or nil,
		qpc_read_us = previous * 1000 / reads,
		qpc_mark_and_read_us = pair_ms * 1000,
		lua_stats = stats,
		lua_kb = collectgarbage("count"),
		game_mode = game_mode and game_mode:game_mode_name(),
		is_server = game_session and game_session:is_server() or false,
		healthbars_enabled = get_mod("Healthbars") and get_mod("Healthbars"):is_enabled(),
		uithrottle_loaded = throttle ~= nil,
		uithrottle_enabled = throttle ~= nil and throttle:is_enabled(),
		markers_by_type = by_type,
	}
end

local function status()
	local swaps = {}

	for i = 1, #B.swaps do
		local swap = B.swaps[i]
		local current = swap.instance_field and rawget(swap.owner, swap.key) or swap.owner[swap.key]

		swaps[i] = swap.label .. "." .. swap.key .. (current == swap.wrapper and "" or " (replaced!)")
	end

	local alive, drawn, visible = marker_counts(world_markers())
	local run = B.run

	return {
		swaps = swaps,
		healthbar_markers = { alive = alive, drawn = drawn, visible = visible },
		units = #B.units,
		knobs = { sleep = B.knob_sleep == true, visible = B.knob_visible == true },
		settings_changed = (function()
			local ids = {}

			for id in pairs(B.settings_backup) do
				ids[#ids + 1] = id
			end

			table.sort(ids)

			return ids
		end)(),
		run = run and {
			done = run.done == true,
			error = run.error,
			block = run.block_index,
			blocks = #run.plan,
			phase = run.phase,
		} or nil,
		results = #B.results,
	}
end

-- ---------------------------------------------------------------------------------------------
-- Commands
-- ---------------------------------------------------------------------------------------------

-- A measurement plan: blocks of `frames` recorded frames, each after `drop` frames that are
-- discarded. `pattern` lists condition names in order; `abba` repeats ABBA `repeats` times.
-- Conditions: { enabled = false } turns Healthbars off through DMF; sleep = true puts every
-- Healthbars marker out of reach (template.max_distance = -1); visible = true keeps every
-- Healthbars bar visible as if it had just taken damage.
local function start(options)
	if #B.swaps == 0 then
		return { error = "install first" }
	end

	if B.run and not B.run.done then
		return { error = "a run is in progress" }
	end

	local conditions = options.conditions or {
		on = { enabled = true },
		off = { enabled = false },
	}
	local pattern = options.pattern

	if not pattern then
		local a, b = options.a or "on", options.b or "off"

		pattern = {}

		for _ = 1, options.repeats or 4 do
			pattern[#pattern + 1] = a
			pattern[#pattern + 1] = b
			pattern[#pattern + 1] = b
			pattern[#pattern + 1] = a
		end
	end

	local plan = {}
	local frames = options.frames or 300

	for i = 1, #pattern do
		local name = pattern[i]
		local condition = conditions[name]

		if not condition then
			return { error = "unknown condition " .. tostring(name) }
		end

		-- Preallocated here, so that recording allocates nothing in game frames.
		local data = {}

		for p = 1, #PROBES do
			local series = {}

			for f = 1, frames do
				series[f] = 0
			end

			data[p] = series
		end

		plan[i] = {
			label = name,
			enabled = condition.enabled,
			sleep = condition.sleep,
			visible = condition.visible,
			data = data,
		}
	end

	if options.clear_results ~= false then
		B.results = {}
	end

	B.run = {
		plan = plan,
		frames = frames,
		drop = options.drop or 60,
		block_index = 1,
		phase = "start",
		final = { enabled = true },
	}

	return { started = #plan, frames = B.run.frames, drop = B.run.drop }
end

local function encode(value)
	local cjson = rawget(_G, "cjson")

	if cjson then
		return cjson.encode(value)
	end

	return tostring(value)
end

local handlers = {
	probe = probe,
	status = status,
	install = install,
	remove = remove,
	start = function()
		return start(cmd)
	end,
	results = results,
	raw = function()
		local block = B.results[cmd.block or 1]

		if not block then
			return { error = "no block " .. tostring(cmd.block) }
		end

		local series = {}

		for p = 1, #PROBES do
			series[PROBES[p]] = block.data[p]
		end

		return { label = block.label, units = "ms, KB, count", series = series }
	end,
	wrap_fn = wrap_fn,
	unwrap_fn = unwrap_fn,
	clear = function()
		B.results = {}

		return { cleared = true }
	end,
	spawn = function()
		return spawn(cmd)
	end,
	despawn = despawn,
	-- Every minion, including the Psykhanium's own enemies (host only).
	despawn_all = function()
		Managers.state.minion_spawn:despawn_all_minions()

		for i = #B.units, 1, -1 do
			B.units[i] = nil
		end

		return { despawned_all = true }
	end,
	show_boss_bars = function()
		return boss_bars(true)
	end,
	hide_boss_bars = function()
		return boss_bars(false)
	end,
	stop_enemies_loop = function()
		return enemies_loop(false)
	end,
	start_enemies_loop = function()
		return enemies_loop(true)
	end,
	settings_apply = function()
		return settings_apply(cmd.values)
	end,
	settings_restore = settings_restore,
	collect_garbage = function()
		local before = collectgarbage("count")

		collectgarbage("collect")
		collectgarbage("collect")

		return { kb_before = before, kb_after = collectgarbage("count") }
	end,
}

local handler = handlers[op]

if not handler then
	return encode({ error = "unknown op " .. tostring(op) })
end

return encode(handler())
