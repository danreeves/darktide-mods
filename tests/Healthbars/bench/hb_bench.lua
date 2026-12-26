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
-- harness's own wrapper. Run { op = "remove" } before any mod reload. Frames are counted in the
-- world-marker element's update; a run's conditions are applied in a swap of UIManager.update,
-- outside the HUD's element loops (see queue_condition).
--
-- Path R (the HUD element HudElementHealthbarsOverhead) is measured through its runtime table,
-- get_mod("Healthbars")._hb_runtime: its update and draw are swapped there (the element reads them
-- at every call), its knobs are the runtime's dev table, its counters come from dev_snapshot, and a
-- condition switches the renderer through Healthbars' dev_set_renderer. A Healthbars with Path R's
-- runtime and no renderer switch (no _renderer) draws with Path R alone: a condition's renderer
-- "r" holds there without a switch, and "markers" is refused (see healthbars_renderer). Its text
-- counters are also read in every recorded frame, after its timed draw.
--
-- The condition { numbers = true } hits the harness's own enemies, one at a time, so that each bar
-- keeps about one damage number (see numbers_tick). Host in the Psykhanium only.
--
-- The condition { status = "free2" | "free4" | "free6" | "dots" | "dots7" } keeps a load of DoTs or
-- damage-free debuffs on the harness's own enemies (see status_tick), and every recorded frame
-- counts the status slots each renderer drew (Path R's from its runtime, the world markers' from
-- their widgets' content). Host in the Psykhanium only.
--
-- Increment 14's timer session (#157, #159) has its own commands: timer_rec records what Time (s)
-- shows on watched enemies frame by frame, with the buffs' fields at each poll and their removals,
-- and timer_dump hands the rows out for tests/Healthbars/tools/timer_check.lua, which checks them
-- offline; hold keeps a buff on an enemy, pause_kw holds an infinite-duration keyword, peer has the
-- status engine follow a host's or a client's rules (Status.set_peer), glyphs measures the time
-- texts' widths, census counts the server's silent renewals and the stream of buff RPCs, and renewals
-- logs the hits Healthbars counts a client's Time (s) from beside the buffs' real starts, and answers
-- whether the players' weapons can be read (see the timer session's sections). Host in the Psykhanium
-- only, but for peer, glyphs and that answer.
--
-- HealthbarMarker.lua:n cites 998ccc2's marker file, the last with the world-marker template,
-- frozen as tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua.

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
	"boss", -- HudElementBossHealth.update + draw, inclusive (boss_upd + boss_drw)
	"boss_upd", -- HudElementBossHealth.update, inclusive (Healthbars' hook on it included)
	"boss_drw", -- HudElementBossHealth.draw, inclusive
	"boss_kb", -- Lua memory allocated inside boss_upd and boss_drw (DMF's hook dispatch included)
	"atk", -- AttackReportManager.add_attack_result, inclusive
	"kb", -- Lua memory allocated inside upd, drw, r_upd and r_drw (GC steps can make it negative)
	"gc_ms", -- Profiler.lua_stats() GC time of the frame, if the engine provides it
	"frame_ms", -- frame time, from the dt the HUD passes to the world-marker update
	"r_upd", -- Path R's update (the runtime's update), inclusive
	"r_drw", -- Path R's draw (the runtime's draw), inclusive
	"r_drawn", -- bars Path R drew in the frame
	"ring", -- attack reports written in the frame (the attack report manager's write index)
	-- Path R's text counters after its draw (R2), only in recorded frames (sample_r_texts):
	"r_texts", -- texts drawn (dev_snapshot's texts_drawn)
	"r_numbers", -- damage numbers live (numbers_live)
	"r_numbered", -- numbered candidates (numbered_candidates)
	"r_numbered_view", -- numbered candidates in view (numbered_in_view)
	"r_dps", -- DPS reports drawn (dps_reports)
	-- Path R's status counters after its draw (R3), only in recorded frames (sample_r_grid):
	"r_grid_records", -- records whose status slots were drawn (dev_snapshot's grid_records)
	"r_grid_icons", -- their icons (grid_icons)
	"r_grid_texts", -- their texts (grid_texts)
	"r_grid_glyphs", -- the texts' characters (grid_glyphs)
	"r_lane", -- enemies whose status poll timers run (status_lane)
	"r_status_only", -- records visible through an active indicator alone (status_only)
	-- The world markers' status slots after their draw, only in recorded frames (sample_marker_slots):
	"m_grid_records", -- visible Healthbars markers with a status slot that draws something
	"m_grid_icons", -- their icons (status_icon_i not nil)
	"m_grid_texts", -- their texts (status_stacks_i not "")
	"m_grid_glyphs", -- the texts' characters
}

local acc = B.acc

for i = 1, #PROBES do
	acc[PROBES[i]] = acc[PROBES[i]] or 0
end

-- Swaps record the version of the harness that installed them: a wrapper from an older one runs
-- that harness's own code (version 1 neither hits nor reads Path R's texts; version 2's hits raise
-- the character's procs; version 3 counts no status slots; version 4 records no timer rows), so
-- start and timer_rec refuse it.
local SWAP_VERSION = 5

-- The numbers condition's state (see numbers_tick). Its counters run over the life of the state;
-- a block keeps them at its recording's start and end.
if not B.numbers then
	B.numbers = {
		on = false,
		-- Set up when a condition turns it on: the enemies it hits, each one's health after its
		-- last hit (false before the first, true once something else hurt it), the attack
		-- function, damage profile and attacker, and the proc events the hits pass as triggered
		-- (made once by numbers_on).
		targets = false,
		n_targets = 0,
		last_health = false,
		attack = false,
		profile = false,
		player_unit = false,
		no_procs = false,
		interval = 0,
		next_t = false,
		cursor = 0,
		-- Turns in a row without a hit.
		misses = 0,
		-- Counters: hits, Lua KB allocated inside them, frames that found the schedule more than an
		-- interval behind, skipped turns by reason, the largest health a hit took since the
		-- condition last went on, and why it stopped (false while it did not).
		hits = 0,
		kb = 0,
		late = 0,
		skipped_guard = 0,
		skipped_gone = 0,
		skipped_aware = 0,
		skipped_foreign = 0,
		max_hit = 0,
		stopped = false,
	}
end

-- The status condition's state (see status_tick). Its counters run over the life of the state; a
-- block keeps them at its recording's start and end.
if not B.status_load then
	B.status_load = {
		on = false,
		-- The load's name and its STATUS_LOADS entry while on.
		load = false,
		spec = false,
		-- Set up when a condition turns it on: the enemies it keeps the load on; per enemy the local
		-- index of its Focus Target (free6; false before its first visit) and its health at its last
		-- visit (dots; false before it).
		targets = false,
		n_targets = 0,
		focus = false,
		last_health = false,
		interval = 0,
		next_t = false,
		cursor = 0,
		-- The enemies the dots load made unkillable, kept so until their DoTs ran out after the load
		-- went off (status_ending), across runs and installs.
		unkillable = {},
		n_unkillable = 0,
		ending_cursor = 0,
		-- The main time of the last health change a visit saw (dots), or false.
		health_changed_t = false,
		-- Counters: enemies visited, stacks added, refreshes at the stack count, skipped visits, frames
		-- that found the schedule more than a period behind, visits that saw a health change, Lua KB
		-- allocated inside the visits, Focus Targets added and removed, enemies made killable again;
		-- and why it stopped (false while it did not).
		visits = 0,
		adds = 0,
		refreshes = 0,
		skipped_gone = 0,
		late = 0,
		health_changes = 0,
		kb = 0,
		focus_added = 0,
		focus_removed = 0,
		made_killable = 0,
		stopped = false,
	}
end

-- The timer session's state (see its sections below): the recording (timer_rec, made in full when
-- a section starts), the holds, the keyword pauses, the peer the harness chose (nil: the buff
-- extensions' own) and the census. A state from an older harness gets the fields it lacks.
if not B.timer then
	B.timer = { on = false, section = 0, n_frames = 0, header = false }
end

if not B.census then
	B.census = { on = false, n_events = 0, counts = {}, longest_dt = 0, last_t = false, header = false }
end

if not B.renewals then
	B.renewals = { on = false, n_rows = 0, lost = 0, header = false }
end

-- The hits HealthbarsRenewals.lua's note wrote, per status state (see hit_noted), and its scratch.
B.noted = B.noted or setmetatable({}, { __mode = "k" })
B.before_note = B.before_note or {}

B.holds = B.holds or {}
B.n_holds = B.n_holds or 0
B.pauses = B.pauses or {}
B.n_pauses = B.n_pauses or 0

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

-- Path R's runtime, or nil for a Healthbars without it.
local function path_r_runtime()
	local healthbars = get_mod("Healthbars")

	return healthbars and rawget(healthbars, "_hb_runtime") or nil
end

-- AttackReportManager's ring has 2048 entries; its write index runs from 1 to 2048
-- (scripts/managers/attack_report/attack_report_manager.lua:23, 58, 143).
local RING_SIZE = 2048

local function ring_write_index()
	local manager = Managers.state and Managers.state.attack_report
	local index = type(manager) == "table" and rawget(manager, "_write_index")

	return type(index) == "number" and index or nil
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

-- The renderer a Healthbars draws with: its renderer switch's choice (_renderer) where it has the
-- switch; else "r" where it has Path R's runtime, its only renderer; else nil (a Healthbars before
-- Path R, or none).
local function healthbars_renderer(healthbars)
	if not healthbars then
		return nil
	end

	local current = rawget(healthbars, "_renderer")

	if current == nil and rawget(healthbars, "_hb_runtime") ~= nil then
		return "r"
	end

	return current
end

-- Switches the renderer through Healthbars' development switch, which needs the mod on; the
-- renderer from before the harness's first switch comes back on remove. Returns whether the
-- renderer is `name` now. A Healthbars without the switch is never switched (see
-- healthbars_renderer), so remove has nothing to switch back.
local function set_renderer(name)
	local healthbars = get_mod("Healthbars")

	if not name or not healthbars then
		return false
	end

	local current = healthbars_renderer(healthbars)

	if current == name then
		return true
	end

	if not healthbars:is_enabled() then
		return false
	end

	if type(healthbars.dev_set_renderer) ~= "function" then
		error("this Healthbars has no dev_set_renderer")
	end

	if B.renderer_before == nil then
		B.renderer_before = current or "markers"
	end

	return healthbars.dev_set_renderer(name) == true
end

-- Path R's knobs, in the runtime's dev table. They outlast the element's detach and attach, so a
-- condition sets them once.
local function set_path_r_knobs(force_visible, sleep, los_assume_clear, los_clear, frustum_check)
	local runtime = path_r_runtime()
	local dev = runtime and runtime.dev

	if not dev then
		return
	end

	dev.force_visible = force_visible
	dev.sleep = sleep
	dev.los_assume_clear = los_assume_clear
	dev.los_clear = los_clear
	dev.frustum_check = frustum_check or false
	B.path_r_knobs_set = force_visible or sleep or los_assume_clear or los_clear or frustum_check or nil
end

-- A condition turns Healthbars off or on through DMF and switches its renderer, and DMF then takes
-- Path R's element out of the player HUD's element array or appends it
-- (dmf/scripts/mods/dmf/modules/gui/custom_hud_elements.lua:40-111, modules/core/toggling.lua:10-22).
-- UIHud.update and UIHud.draw walk that array with a limit fixed when the loop starts and index
-- every element (scripts/managers/ui/ui_hud.lua:373-375, 427-429), and the frame boundary runs
-- inside the world-marker element's update: an element taken out there leaves the loop a nil at
-- its end, and the game crashes. So the frame boundary only queues a condition, and the
-- UIManager.update swap applies it at the start of the next frame, before the HUD's update
-- (scripts/game_states/state_game.lua:431, 513; scripts/managers/ui/ui_manager.lua:1147-1156).
-- `block_index` is false for the condition that ends a run.
local function queue_condition(condition, block_index)
	B.pending_condition = condition
	B.pending_block = block_index
end

-- ---------------------------------------------------------------------------------------------
-- The numbers condition: hits on the harness's own enemies that keep about one damage number on
-- each bar (R-17, R-19). Host in the Psykhanium only.
--
-- Each hit is the call the game's knocked-down tick makes, Attack.execute with the damage profile
-- knocked_down_tick (scripts/settings/buff/player_buff_templates.lua:118-123), with the local
-- player as the attacking unit, a melee attack type and the torso as the hit zone, as the game's
-- own test hooks hit a minion for a player (scripts/game_states/game/state_gameplay_testify.lua:
-- 278-289). On the host Attack.execute deals the damage through Damage.deal_damage, so the health
-- extension changes, and writes the attack report with the player as the attacker
-- (scripts/utilities/attack/attack.lua:385, 396, 545): the world markers read the first, Path R
-- the second and then the first, as after the player's own hit. The profile has no impact power
-- (scripts/settings/damage/damage_profiles/common_damage_profile_templates.lua:602-639), so the hit
-- adds nothing to the stagger pool and never staggers (scripts/utilities/attack/
-- stagger_calculation.lua:15-58, stagger.lua:69-117); at power level 100 it deals 0.14 x 100 =
-- 14 before the player's damage buffs (power_level_settings.lua:21-54, damage_calculation.lua:
-- 235-246). The hit asks the minion to aggro (attack.lua:1013-1018), which an enemy the harness
-- spawned ignores, its perception being off (scripts/utilities/minion_perception.lua:19-22).
-- There is no hit position, so the crosshair shows no hit marker (attack_report_manager.lua:
-- 245-248). The hit raises none of the attacker's procs: it passes every proc event the attack
-- path raises for the attacker as already triggered (triggered_proc_events, attack.lua:181,
-- 561-567, 600, 644, 688, 732), as the game does so that a hit does not proc twice
-- (broker_buff_templates.lua:2127-2166). Otherwise a talent like Kinetic Flayer
-- (psyker_smite_on_hit, psyker_buff_templates.lua:1988-2087: a smite at a hit on an elite, a
-- special or a monster, at most every 12 s) would hit a Rager later in the buff update, outside
-- the guard, and kill and stagger it, and a bleed, burn or electrocute blessing would put a DoT
-- or a stagger on every target. The health change and the attack report stay those of a player's
-- hit. A leech stat still heals the player (damage.lua:138-156) and the stats hook still records
-- the damage (attack.lua:870); the tester's own hit shows as health lost between two of the
-- harness's hits, and that enemy leaves the rotation.
--
-- Never kills: before each hit the enemy's health must stay at least NUMBERS_FLOOR of its maximum
-- after a hit as large as the bound (NUMBERS_FIRST_BOUND of the maximum until a hit was measured
-- since the condition went on, then twice the largest so far), else its turn is skipped. A hit
-- larger than the bound it was allowed by stops the condition at once, so only that one hit can
-- end below the floor, and it would need more than half the enemy's health to kill it. Never
-- touches the player: it hits only live minions the harness spawned whose perception is off, and
-- nothing it calls takes a duration.
-- ---------------------------------------------------------------------------------------------

-- Seconds between two hits on one enemy: a number lives 3 s and hits within 0.2 s merge, so each
-- bar holds one number, two for the last 0.5 s of each.
local NUMBERS_PERIOD = 2.5
local NUMBERS_PROFILE = "knocked_down_tick"
local NUMBERS_POWER_LEVEL = 100
local NUMBERS_FLOOR = 0.5
local NUMBERS_FIRST_BOUND = 0.1
-- The Psykhanium's game mode, where the numbers and status conditions run.
local PSYKHANIUM_GAME_MODE = "shooting_range"
local NUMBERS_COUNTERS = { "hits", "kb", "late", "skipped_guard", "skipped_gone", "skipped_aware", "skipped_foreign" }

-- A live minion: never the player or another player's unit.
local function is_live_minion(unit)
	local unit_data = HEALTH_ALIVE[unit] and ScriptUnit.has_extension(unit, "unit_data_system")
	local breed = unit_data and unit_data:breed()

	return breed ~= nil and breed.breed_type == "minion"
end

-- Why the condition `what` (numbers or status) can't run here, or nil: the Psykhanium as host,
-- with live minions the harness spawned.
local function host_refusal(what)
	local state = Managers.state
	local game_mode = state and state.game_mode
	local mode_name = game_mode and game_mode:game_mode_name()

	if mode_name ~= PSYKHANIUM_GAME_MODE then
		return what .. ": only in the Psykhanium (game mode " .. tostring(mode_name) .. ")"
	end

	local game_session = state.game_session

	if not (game_session and game_session:is_server()) then
		return what .. ": only as host"
	end

	for i = 1, #B.units do
		if is_live_minion(B.units[i]) then
			return nil
		end
	end

	return what .. ": no live enemy the harness spawned (spawn first)"
end

local function numbers_refusal()
	return host_refusal("numbers")
end

-- Turns the condition on, set up once: a condition that keeps it on keeps its schedule. Errors
-- (caught by apply_pending, which ends the run) where it can't run.
local function numbers_on()
	local nb = B.numbers

	if nb.on then
		return
	end

	local refusal = numbers_refusal()

	if refusal then
		error(refusal, 0)
	end

	local player = Managers.player:local_player(1)
	local player_unit = player and player.player_unit

	if not (player_unit and ALIVE[player_unit]) then
		error("numbers: no live local player unit", 0)
	end

	local profile = require("scripts/settings/damage/damage_profile_templates")[NUMBERS_PROFILE]

	if not profile then
		error("numbers: no damage profile " .. NUMBERS_PROFILE, 0)
	end

	-- The targets, fixed until the condition goes off; numbers_refusal found at least one.
	local targets, last_health = {}, {}

	for i = 1, #B.units do
		local unit = B.units[i]

		if is_live_minion(unit) then
			targets[#targets + 1] = unit
			last_health[unit] = false
		end
	end

	nb.targets, nb.n_targets, nb.last_health = targets, #targets, last_health
	nb.attack = require("scripts/utilities/attack/attack").execute
	nb.profile, nb.player_unit = profile, player_unit
	-- Every proc event the attack path raises for the attacker, passed as already triggered so
	-- that the hit raises none (proc event names are their own values, buff_settings.lua:706). Set
	-- here, not where B.numbers is made: a state from an older harness lives on in the game.
	nb.no_procs = nb.no_procs or { on_hit = true, on_damage_dealt = true, on_kill = true,
		on_bleed_on_activated_hit_trait_hit = true }
	nb.interval = NUMBERS_PERIOD / #targets
	nb.next_t, nb.cursor, nb.misses, nb.stopped = false, 0, 0, false
	-- The guard's bound starts again from NUMBERS_FIRST_BOUND: another character or loadout may hit
	-- harder than the last condition's hits.
	nb.max_hit = 0
	nb.on = true
end

local function numbers_off()
	local nb = B.numbers

	nb.on = false
	nb.targets, nb.last_health, nb.player_unit = false, false, false
end

-- Stops the condition and the run, whose remaining blocks would have no hits: the run's final
-- condition is applied at the next frame's start.
local function numbers_stop(nb, reason)
	numbers_off()
	nb.stopped = reason

	local run = B.run

	if run and not run.done then
		run.done = true
		run.error = reason
		queue_condition(run.final or {}, false)
	end
end

-- One enemy: 1 hit, 0 skipped, -1 the condition stopped.
local function numbers_try(nb, unit)
	local health = HEALTH_ALIVE[unit] and ScriptUnit.has_extension(unit, "health_system")

	if not health then
		nb.skipped_gone = nb.skipped_gone + 1

		return 0
	end

	local perception = ScriptUnit.has_extension(unit, "perception_system")

	if not (perception and perception:is_perception_disabled()) then
		nb.skipped_aware = nb.skipped_aware + 1

		return 0
	end

	local max_health = health:max_health()
	local before = health:current_health()
	local last = nb.last_health[unit]

	-- Hurt by something else since its last hit (the tester's hit, say; the hits raise no procs):
	-- out of the rotation for good.
	if last == true or last and before < last - 1e-6 then
		nb.last_health[unit] = true
		nb.skipped_foreign = nb.skipped_foreign + 1

		return 0
	end

	local bound = nb.max_hit > 0 and 2 * nb.max_hit or NUMBERS_FIRST_BOUND * max_health

	if before - bound < NUMBERS_FLOOR * max_health then
		nb.skipped_guard = nb.skipped_guard + 1

		return 0
	end

	-- The hit's add_attack_result goes through the atk timing wrapper: its time is taken out
	-- again, as it is not Healthbars'.
	local atk = acc.atk
	local kb = collectgarbage("count")
	local ok, err = pcall(nb.attack, unit, nb.profile, "target_index", 1, "target_number", 1, "power_level",
		NUMBERS_POWER_LEVEL, "hit_zone_name", "torso", "attacking_unit", nb.player_unit, "attack_type", "melee",
		"is_critical_strike", false, "instakill", false, "triggered_proc_events", nb.no_procs)

	nb.kb = nb.kb + collectgarbage("count") - kb
	acc.atk = atk
	nb.hits = nb.hits + 1

	if not ok then
		numbers_stop(nb, "numbers: Attack.execute failed: " .. tostring(err))

		return -1
	end

	local after = health:current_health()
	local dealt = before - after

	nb.last_health[unit] = after

	if dealt > bound then
		numbers_stop(nb, string.format("numbers: a hit took %.1f health, more than the %.1f the guard allowed " ..
			"(the character's damage buffs?); stopped", dealt, bound))

		return -1
	end

	if dealt > nb.max_hit then
		nb.max_hit = dealt
	end

	return 1
end

-- Every frame while the condition is on, from the UIManager.update swap: the start of the frame,
-- before the HUD's update, outside every timed section. Every NUMBERS_PERIOD / targets seconds the
-- next target in turn gets its hit, so each one every NUMBERS_PERIOD: at most one hit a frame (a
-- frame that finds the schedule more than an interval behind counts as late). A target that fails
-- a check leaves its turn empty, and a whole pass of empty turns stops the condition and the run.
-- Nothing is allocated unless a hit is made.
local function numbers_tick(nb, t)
	local due = nb.next_t

	if due and t < due then
		return
	end

	due = (due or t) + nb.interval

	if due <= t then
		nb.late = nb.late + 1
		due = t + nb.interval
	end

	nb.next_t = due

	local n = nb.n_targets
	local i = nb.cursor % n + 1

	nb.cursor = i

	local verdict = numbers_try(nb, nb.targets[i])

	if verdict > 0 then
		nb.misses = 0
	elseif verdict == 0 then
		nb.misses = nb.misses + 1

		if nb.misses >= n then
			numbers_stop(nb, string.format("numbers: every enemy was skipped in turn (skips so far: %d at the %d %% " ..
				"floor, %d gone, %d not passive, %d hurt by something else): despawn and spawn new ones; stopped",
				nb.skipped_guard, NUMBERS_FLOOR * 100, nb.skipped_gone, nb.skipped_aware, nb.skipped_foreign))
		end
	end
end

-- The numbers counters into a table of the block's, which the run's start already gave every
-- field.
local function snapshot_numbers(out)
	local nb = B.numbers

	for i = 1, #NUMBERS_COUNTERS do
		local name = NUMBERS_COUNTERS[i]

		out[name] = nb[name]
	end
end

-- ---------------------------------------------------------------------------------------------
-- The status condition: a load of damage-free debuffs or of DoTs kept on the harness's own
-- enemies, for the status grid's rows (R-20 to R-26). Host in the Psykhanium only.
--
-- A load is a list of buff templates, each with a stack count. A visit gives one enemy each buff of
-- its load up to that count, through its buff extension's add_internally_controlled_buff with no
-- owner unit, as the game adds Empyric Shock
-- (scripts/settings/buff/archetype_buff_templates/psyker_buff_templates.lua:3562). With no owner
-- nothing reaches a player: a buff's events are raised on its owner's extension too
-- (scripts/extension_systems/buff/buff_extension_base.lua:1426-1451), and a DoT's tick then has no
-- attacker, Bleed's the enemy itself (scripts/settings/buff/weapon_buff_templates.lua:65-96,
-- 119-252, 253-332, 1467-1492, 2482-2514). A buff already at its count gets
-- refresh_duration_of_stacking_buff instead: its start time moves and no stack is added
-- (buff_extension_base.lua:646-651), so the enemy's indicators keep their signature (no repack, no
-- window). An add does the same only at the template's cap, its max_stacks where it sets no other
-- (scripts/settings/buff/buff_templates.lua:15-17; buff_extension_base.lua:614-644): the timed
-- debuffs are held there, the DoTs but Phosphor Burn below it, where each add adds a stack
-- (buff_extension_base.lua:484-512). A buff with a duration finishes on it however it was added
-- (scripts/extension_systems/buff/buffs/buff.lua:28-61; buff_extension_base.lua:221-233), so each
-- enemy is visited every `period` seconds, less than every timed buff's duration (checked when the
-- load goes on). Focus Target
-- (veteran_improved_tag_debuff) has no duration: it is added once per enemy as an externally
-- controlled buff, kept by its local index, and removed by it when the load goes off
-- (scripts/extension_systems/buff/minion_buff_extension.lua:285-335).
--
-- The visits run in the UIManager.update swap, at the start of the frame, outside every timed
-- section, spread out: one enemy every period / N seconds, at most STATUS_VISITS_PER_FRAME in a
-- frame; a frame that finds the schedule more than a period behind starts it again from there and
-- counts as late. A frame without a visit allocates nothing.
--
-- Never kills, never staggers: the debuffs deal no damage. The DoTs deal theirs through the game's
-- Attack.execute in their interval functions, with no impact power
-- (scripts/settings/damage/damage_profiles/buff_damage_profile_templates.lua:301-356, 417-466,
-- 652-683), so they add nothing to a stagger (scripts/utilities/attack/stagger_calculation.lua:
-- 66-93, 127-159); the dots load makes its enemies unkillable first
-- (scripts/extension_systems/health/health_extension.lua:208-218), and they stay so after it went
-- off until their DoTs ran out (status_ending) or they are despawned. Never touches the player:
-- only live minions the harness spawned, no owner unit, no attack of its own.
-- ---------------------------------------------------------------------------------------------

-- The most enemies one frame visits.
local STATUS_VISITS_PER_FRAME = 4

-- The loads: each buff as { template, stacks }, and n_buffs; `period`, the seconds between two
-- visits of one enemy; Focus Target in free6; unkillable enemies in dots and dots7. The debuffs are
-- held at their stack caps or max_stacks, the DoTs at 8 stacks (Phosphor Burn at its 1). Their
-- indicators in the default display modes (Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua:
-- 163-290): free2 2 icons and 1 text (Brittleness's centred "40%"; Melee damage taken an icon);
-- free4 4 and 3 (Skullcrusher's and Thunderstrike's "8"); free6 6 and 5 (Increased damage taken's
-- percent, Empyric Shock's "5"); dots 6 and 5 (every DoT's "8" but Phosphor Burn's icon); dots7
-- dots's and Sanctification's "8", 7 and 6. dots7 is dots with Sanctification (holy) added, a load
-- of its own so that R-22's dots runs stay comparable; holy lasts 1 s before its drain
-- (scripts/settings/buff/weapon_buff_templates.lua:3120-3144), so its enemies are visited every
-- 0.5 s.
local STATUS_LOADS = {
	free2 = {
		period = 2,
		buffs = { { "rending_debuff", 16 }, { "ogryn_staggering_damage_taken_increase", 1 } },
	},
	free4 = {
		period = 2,
		buffs = {
			{ "rending_debuff", 16 }, { "ogryn_staggering_damage_taken_increase", 1 },
			{ "increase_damage_received_while_staggered", 8 }, { "increase_impact_received_while_staggered", 8 },
		},
	},
	free6 = {
		period = 2,
		buffs = {
			{ "rending_debuff", 16 }, { "ogryn_staggering_damage_taken_increase", 1 },
			{ "increase_damage_received_while_staggered", 8 }, { "increase_impact_received_while_staggered", 8 },
			{ "psyker_force_staff_quick_attack_debuff", 5 },
		},
		focus = "veteran_improved_tag_debuff",
	},
	dots = {
		period = 1,
		buffs = {
			{ "bleed", 8 }, { "bleed_long", 8 }, { "flamer_assault", 8 }, { "phosphor_burn", 1 }, { "warp_fire", 8 },
			{ "neurotoxin_interval_buff", 8 },
		},
		unkillable = true,
	},
	dots7 = {
		period = 0.5,
		buffs = {
			{ "bleed", 8 }, { "bleed_long", 8 }, { "flamer_assault", 8 }, { "phosphor_burn", 1 }, { "warp_fire", 8 },
			{ "neurotoxin_interval_buff", 8 }, { "holy", 8 },
		},
		unkillable = true,
	},
}

for _, spec in pairs(STATUS_LOADS) do
	spec.n_buffs = #spec.buffs
end

-- The templates of Healthbars' DoT indicators (HealthbarsStatus.lua's registry, its first seven
-- entries), whose ticks deal damage: an enemy the harness gives one of them is made unkillable first,
-- and is made killable again only once none of them is left on it (status_end_unit).
local DOT_TEMPLATES = { "bleed", "bleed_long", "flamer_assault", "phosphor_burn", "holy", "warp_fire",
	"neurotoxin_interval_buff", "neurotoxin_interval_buff2", "neurotoxin_interval_buff3", "exploding_toxin_interval_buff" }
local DOT_TEMPLATE_COUNT = #DOT_TEMPLATES
local IS_DOT_TEMPLATE = {}

for i = 1, DOT_TEMPLATE_COUNT do
	IS_DOT_TEMPLATE[DOT_TEMPLATES[i]] = true
end

-- The condition's counters, which a block keeps at its recording's start and end.
local STATUS_LOAD_COUNTERS = { "visits", "adds", "refreshes", "skipped_gone", "late", "health_changes", "kb",
	"focus_added", "focus_removed", "made_killable" }

-- Why the status condition can't run here, or nil (see host_refusal).
local function status_refusal()
	return host_refusal("status")
end

-- Removes enemy i's Focus Target by its local index, while the enemy still carries it.
local function status_remove_focus(sl, i)
	local index = sl.focus[i]
	local unit = sl.targets[i]
	local buff_extension = index and ALIVE[unit] and ScriptUnit.has_extension(unit, "buff_system")

	if buff_extension and buff_extension:has_running_buff_with_index(index) then
		buff_extension:remove_externally_controlled_buff(index)
		sl.focus_removed = sl.focus_removed + 1
	end

	sl.focus[i] = false
end

-- Makes `unit` unkillable (scripts/extension_systems/health/health_extension.lua:208-218) and lists
-- it once among the enemies the harness keeps so until their DoTs ran out (status_ending). The
-- caller checked that its health extension can be made unkillable.
local function make_unkillable(sl, unit)
	ScriptUnit.has_extension(unit, "health_system"):set_unkillable(true)

	local units = sl.unkillable

	for k = 1, sl.n_unkillable do
		if units[k] == unit then
			return
		end
	end

	sl.n_unkillable = sl.n_unkillable + 1
	units[sl.n_unkillable] = unit
end

-- Whether `unit`'s health extension can be made unkillable.
local function can_be_unkillable(unit)
	local health_extension = ScriptUnit.has_extension(unit, "health_system")

	return health_extension ~= nil and type(health_extension.set_unkillable) == "function"
end

-- Turns the condition off: no more visits, and every Focus Target removed by its index. The dots
-- load's enemies stay unkillable until their DoTs ran out (status_ending). Returns the first error a
-- removal raised, or nil.
local function status_off()
	local sl = B.status_load

	if not sl.on then
		return nil
	end

	sl.on = false

	local failed

	if sl.focus then
		for i = 1, sl.n_targets do
			local ok, err = pcall(status_remove_focus, sl, i)

			if not ok and not failed then
				failed = tostring(err)
			end
		end
	end

	sl.load, sl.spec, sl.targets, sl.n_targets, sl.focus, sl.last_health = false, false, false, 0, false, false
	sl.next_t = false

	return failed
end

-- Turns the condition on with load `name`, set up once: a condition that keeps the same load keeps
-- its schedule. Errors (caught by apply_pending, which ends the run) where it can't run.
local function status_on(name)
	local sl = B.status_load

	if sl.on then
		if sl.load == name then
			return
		end

		local failed = status_off()

		if failed then
			error("status: removing Focus Target failed: " .. failed, 0)
		end
	end

	local spec = STATUS_LOADS[name]

	if not spec then
		error("status: no load " .. tostring(name) .. " (free2, free4, free6, dots or dots7)", 0)
	end

	local refusal = status_refusal()

	if refusal then
		error(refusal, 0)
	end

	-- Each buff as the game defines it: stacking to at least the load's count, and timed longer than
	-- a period; Focus Target without a duration. A game update that changes one stops here.
	local templates = require("scripts/settings/buff/buff_templates")

	for b = 1, spec.n_buffs do
		local buff_name, stacks = spec.buffs[b][1], spec.buffs[b][2]
		local template = templates[buff_name]

		if not template then
			error("status: no buff template " .. buff_name, 0)
		elseif type(template.max_stacks) ~= "number" or template.max_stacks < stacks then
			error("status: " .. buff_name .. " does not stack to " .. stacks, 0)
		elseif type(template.duration) ~= "number" or template.duration <= spec.period then
			error("status: " .. buff_name .. " does not last longer than a visit's period of " .. spec.period .. " s", 0)
		end
	end

	if spec.focus then
		local template = templates[spec.focus]

		if not template or template.duration ~= nil then
			error("status: " .. spec.focus .. " is missing or has a duration", 0)
		end
	end

	-- The targets, fixed until the condition goes off; status_refusal found at least one live minion.
	local targets = {}

	for i = 1, #B.units do
		local unit = B.units[i]

		if is_live_minion(unit) and ScriptUnit.has_extension(unit, "buff_system") then
			if spec.unkillable and not can_be_unkillable(unit) then
				error("status: an enemy's health extension can't be made unkillable", 0)
			end

			targets[#targets + 1] = unit
		end
	end

	local n = #targets

	if n == 0 then
		error("status: no live enemy the harness spawned has a buff extension", 0)
	end

	local focus, last_health = false, false

	if spec.focus then
		focus = {}

		for i = 1, n do
			focus[i] = false
		end
	end

	-- The dots loads: every target unkillable before its first DoT, and listed once for status_ending.
	if spec.unkillable then
		last_health = {}

		for i = 1, n do
			last_health[i] = false
			make_unkillable(sl, targets[i])
		end
	end

	-- The buffs' own clock, as the game's adds pass it.
	sl.fixed_time = require("scripts/utilities/fixed_frame").get_latest_fixed_time
	sl.load, sl.spec = name, spec
	sl.targets, sl.n_targets, sl.focus, sl.last_health = targets, n, focus, last_health
	sl.interval = spec.period / n
	sl.next_t, sl.cursor, sl.health_changed_t, sl.stopped = false, 0, false, false
	sl.on = true
end

-- Stops the condition and the run, whose remaining blocks would have no load: the run's final
-- condition is applied at the next frame's start.
local function status_stop(reason)
	local failed = status_off()
	local sl = B.status_load

	sl.stopped = failed and reason .. "; removing Focus Target failed: " .. failed or reason

	local run = B.run

	if run and not run.done then
		run.done = true
		run.error = sl.stopped
		queue_condition(run.final or {}, false)
	end
end

-- One enemy's visit: each buff of the load up to its count, or its start time refreshed at the
-- count; Focus Target once; the dots load also reads its health. An enemy that is gone or dead
-- skips its turn.
local function status_visit(sl, i, t)
	local unit = sl.targets[i]
	local buff_extension = HEALTH_ALIVE[unit] and ScriptUnit.has_extension(unit, "buff_system")

	if not buff_extension then
		sl.skipped_gone = sl.skipped_gone + 1

		return
	end

	local kb = collectgarbage("count")
	local fixed_t = sl.fixed_time()
	local spec = sl.spec
	local buffs = spec.buffs

	for b = 1, spec.n_buffs do
		local buff = buffs[b]
		local name, stacks = buff[1], buff[2]
		local current = buff_extension:current_stacks(name)

		if current < stacks then
			for _ = current + 1, stacks do
				buff_extension:add_internally_controlled_buff(name, fixed_t)
			end

			sl.adds = sl.adds + stacks - current
		else
			buff_extension:refresh_duration_of_stacking_buff(name, fixed_t)
			sl.refreshes = sl.refreshes + 1
		end
	end

	local focus = spec.focus

	if focus and not sl.focus[i] then
		local _, index = buff_extension:add_externally_controlled_buff(focus, fixed_t)

		if not index then
			error("no local index for " .. focus)
		end

		sl.focus[i] = index
		sl.focus_added = sl.focus_added + 1
	end

	local last_health = sl.last_health

	if last_health then
		local health_extension = ScriptUnit.has_extension(unit, "health_system")
		local health = health_extension and health_extension:current_health()

		if health and health ~= last_health[i] then
			last_health[i] = health
			sl.health_changes = sl.health_changes + 1
			sl.health_changed_t = t
		end
	end

	sl.kb = sl.kb + collectgarbage("count") - kb
	sl.visits = sl.visits + 1
end

-- Every frame while the condition is on, from the UIManager.update swap: the start of the frame,
-- before the HUD's update, outside every timed section. The next enemies in turn get their visits
-- while due, so each one every period, at most STATUS_VISITS_PER_FRAME a frame. A visit that
-- raises stops the condition and the run.
local function status_tick(sl, t)
	local due = sl.next_t

	if due and t < due then
		return
	end

	if not due then
		due = t
	elseif t - due > sl.spec.period then
		sl.late = sl.late + 1
		due = t
	end

	local n, interval = sl.n_targets, sl.interval

	for _ = 1, STATUS_VISITS_PER_FRAME do
		local i = sl.cursor % n + 1

		sl.cursor = i

		local ok, err = pcall(status_visit, sl, i, t)

		if not ok then
			status_stop("status: a visit failed: " .. tostring(err))

			return
		end

		due = due + interval

		if t < due then
			break
		end
	end

	sl.next_t = due
end

-- Whether enemy i of the unkillable list is done: despawned, or killable again once none of the
-- DoT templates is left on it (the dots loads' and those the timer session's holds give).
local function status_end_unit(sl, i)
	local unit = sl.unkillable[i]

	if not ALIVE[unit] then
		return true
	end

	local buff_extension = ScriptUnit.has_extension(unit, "buff_system")

	if buff_extension then
		for b = 1, DOT_TEMPLATE_COUNT do
			if buff_extension:has_buff_using_buff_template(DOT_TEMPLATES[b]) then
				return false
			end
		end
	end

	local health_extension = ScriptUnit.has_extension(unit, "health_system")

	if health_extension then
		health_extension:set_unkillable(false)
		sl.made_killable = sl.made_killable + 1
	end

	return true
end

-- Every frame while no load is on, no timer section records and nothing is held, and an enemy the
-- harness made unkillable is left, from the UIManager.update swap: one enemy in turn, made killable
-- again once its DoTs ran out. An enemy whose check raises leaves the list as it is, unkillable, and
-- the reason is kept.
local function status_ending(sl)
	local n = sl.n_unkillable
	local i = sl.ending_cursor % n + 1
	local ok, done = pcall(status_end_unit, sl, i)

	if not ok then
		sl.stopped = "status: an enemy stays unkillable: " .. tostring(done)
		done = true
	end

	if done then
		local units = sl.unkillable

		units[i] = units[n]
		units[n] = nil
		sl.n_unkillable = n - 1
		sl.ending_cursor = i - 1
	else
		sl.ending_cursor = i
	end
end

-- The status condition's counters into a table of the block's, which the run's start already gave
-- every field.
local function snapshot_status_load(out)
	local sl = B.status_load

	for i = 1, #STATUS_LOAD_COUNTERS do
		local name = STATUS_LOAD_COUNTERS[i]

		out[name] = sl[name]
	end
end

-- ---------------------------------------------------------------------------------------------
-- The timer session in the frame (increment 14; tests/Healthbars/bench/README.md, "Protocol:
-- increment 14, timers (D1)"): holds, keyword pauses and the census's frame clock. Their commands
-- run as host in the Psykhanium only. They run in the UIManager.update swap at the start of the
-- frame, as the status condition's visits do: after the gameplay update, in which the buffs updated,
-- and before the HUD's (scripts/game_states/state_game.lua:426-431, 513), outside every timed
-- section, on the gameplay clock the buffs keep (buff.lua:29-62). Without a gameplay timer (a state
-- change left the Psykhanium) they end. Nothing here kills: a hold touches only the harness's own
-- enemies and makes one unkillable before its first DoT.
--
-- Externally controlled buffs still end on their durations, so a hold keeps a buff up as the status
-- condition does: every `period` seconds (0.3) it adds the buff up to its count, or at the count
-- refreshes it after checking that its instance exists (refresh_duration_of_stacking_buff errors
-- without one, scripts/extension_systems/buff/buff_extension_base.lua:646-651), until it is
-- released. Its adds have no owner unit, or another harness enemy as the owner
-- (scripts/extension_systems/buff/utility/buff_args.lua), whose burning_duration stat a new burning
-- interval buff's duration takes (scripts/extension_systems/buff/buffs/interval_buff.lua:66-118). A
-- hold can instead add stacks once (`add`), or call add_duration_of_stacking_buff once
-- (`add_duration`, buff_extension_base.lua:653-657).
--
-- A pause holds an infinite-duration keyword in the enemy's _keywords for a span. The minion's update
-- rebuilds them at its end (buff_extension_base.lua:380-404; minion_buff_extension.lua:100-105), so
-- the pause writes the keyword again after every update, and the next update's buffs read it
-- (conditional_infinite_duration_func, scripts/settings/buff/weapon_buff_templates.lua:78-80,
-- 3137-3139; buff.lua:29-50).
-- ---------------------------------------------------------------------------------------------

local function gameplay_time()
	return Managers.time:time("gameplay")
end

-- The gameplay time, or nil without a gameplay timer (time_manager.lua:40-42).
local function gameplay_clock()
	local time_manager = Managers.time

	if time_manager and time_manager:has_timer("gameplay") then
		return time_manager:time("gameplay")
	end

	return nil
end

-- One visit of `hold`: up to its count, else a refresh at it; or its one-off add or add_duration.
-- Raises when the enemy is gone, or when it would get a DoT and can't be made unkillable.
local function hold_visit(hold, sl)
	local unit = hold.unit
	local buff_extension = HEALTH_ALIVE[unit] and ScriptUnit.has_extension(unit, "buff_system")

	if not buff_extension then
		error("the enemy is gone", 0)
	end

	local name, kind = hold.name, hold.kind
	local instance = rawget(buff_extension, "_stacking_buffs")[name]
	local fixed_t = hold.fixed_time()
	local adds = 0

	if kind == "add_duration" then
		if not instance then
			error("no " .. name .. " to add a duration to", 0)
		end

		buff_extension:add_duration_of_stacking_buff(name, hold.amount)
		hold.done = hold.done + 1

		return
	elseif kind == "add" then
		adds = hold.count
	else
		local current = buff_extension:current_stacks(name)

		if current < hold.count then
			adds = hold.count - current
		elseif instance then
			buff_extension:refresh_duration_of_stacking_buff(name, fixed_t)
			hold.refreshes = hold.refreshes + 1
		end
	end

	if adds > 0 then
		if IS_DOT_TEMPLATE[name] then
			if not can_be_unkillable(unit) then
				error("the enemy can't be made unkillable", 0)
			end

			make_unkillable(sl, unit)
		end

		local owner = hold.owner

		for _ = 1, adds do
			if owner then
				buff_extension:add_internally_controlled_buff(name, fixed_t, "owner_unit", owner)
			else
				buff_extension:add_internally_controlled_buff(name, fixed_t)
			end
		end

		hold.adds = hold.adds + adds
		hold.done = hold.done + 1
	end
end

-- Takes entry i out of a list of n (swap-remove); returns the new count.
local function drop_at(list, i, n)
	list[i] = list[n]
	list[n] = nil

	return n - 1
end

-- The holds that are due visit their enemies; a released hold, a one-off one once done and one
-- whose visit raised (B.hold_error keeps why) leave the list. Nothing is allocated unless a visit
-- adds or fails.
local function hold_tick(now)
	local holds, sl = B.holds, B.status_load
	local i = 1

	while i <= B.n_holds do
		local hold = holds[i]
		local over = hold.until_t and now >= hold.until_t

		if not over and now >= hold.next_t then
			local ok, err = pcall(hold_visit, hold, sl)

			hold.next_t = now + hold.period

			if not ok then
				B.hold_error = hold.name .. " on enemy " .. hold.index .. ": " .. tostring(err)
				over = true
			elseif hold.kind ~= "hold" then
				over = true
			end
		end

		if over then
			B.n_holds = drop_at(holds, i, B.n_holds)
		else
			i = i + 1
		end
	end
end

-- Every pause writes its keyword into its enemy's keywords until its span ends or the enemy is gone.
local function pause_tick(now)
	local pauses = B.pauses
	local i = 1

	while i <= B.n_pauses do
		local pause = pauses[i]
		local unit = pause.unit
		local buff_extension = now < pause.until_t and HEALTH_ALIVE[unit] and ScriptUnit.has_extension(unit, "buff_system")
		local keywords = buff_extension and rawget(buff_extension, "_keywords")

		if keywords then
			keywords[pause.keyword] = true
			pause.frames = pause.frames + 1
			i = i + 1
		else
			B.n_pauses = drop_at(pauses, i, B.n_pauses)
		end
	end
end

-- The timer session's work at the start of the frame (see above). The census's frame clock keeps
-- the longest gameplay frame while it counts, for timer_check's shadow.
local function timer_frame_start()
	local census = B.census
	local now = gameplay_clock()

	if not now then
		B.n_holds, B.n_pauses, census.on = 0, 0, false

		for k in pairs(B.holds) do
			B.holds[k] = nil
		end

		for k in pairs(B.pauses) do
			B.pauses[k] = nil
		end

		return
	end

	if B.n_holds > 0 then
		hold_tick(now)
	end

	if B.n_pauses > 0 then
		pause_tick(now)
	end

	if census.on then
		local last = census.last_t

		if last and now - last > census.longest_dt then
			census.longest_dt = now - last
		end

		census.last_t = now
	end
end

local function apply_condition(condition)
	set_healthbars_enabled(condition.enabled ~= false)

	if condition.enabled ~= false then
		set_renderer(condition.renderer)
	end

	B.knob_sleep = condition.sleep == true
	B.knob_visible = condition.visible == true

	if not B.knob_sleep then
		restore_max_distance()
	end

	-- The same conditions for Path R: visible keeps every bar showing (force_visible), sleep
	-- returns from the draw before any camera work.
	set_path_r_knobs(B.knob_visible, B.knob_sleep, condition.los_assume_clear == true, condition.los_clear == true,
		condition.frustum_check == true)

	if condition.numbers == true then
		numbers_on()
	else
		numbers_off()
	end

	if condition.status ~= nil then
		status_on(condition.status)
	else
		local failed = status_off()

		if failed then
			error("status: removing Focus Target failed: " .. failed, 0)
		end
	end
end

local function apply_pending()
	local condition = B.pending_condition

	if not condition then
		return
	end

	local block_index = B.pending_block

	B.pending_condition = nil
	B.pending_block = nil

	local ok, err = pcall(apply_condition, condition)
	local run = B.run

	if not ok then
		-- No hits and no load under a condition that was not applied in full.
		numbers_off()
		status_off()

		if block_index and run and not run.done then
			run.done = true
			run.error = "applying block " .. tostring(block_index) .. ": " .. tostring(err)
		end
	end
end

-- The UIManager.update swap's work at the start of every frame: a queued condition, then the
-- numbers condition's hit, if one is due, then the status condition's visits, or while no load is
-- on (and no timer section or hold keeps them), one of the unkillable enemies checked for its DoTs'
-- end; then the timer session's holds, pauses and census clock.
local function frame_start(t)
	B.last_frame_t = t
	apply_pending()

	local nb = B.numbers

	if nb.on then
		numbers_tick(nb, t)
	end

	local sl = B.status_load

	if sl.on then
		status_tick(sl, t)
	elseif sl.n_unkillable > 0 and not B.timer.on and B.n_holds == 0 then
		status_ending(sl)
	end

	if B.n_holds > 0 or B.n_pauses > 0 or B.census.on then
		timer_frame_start()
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

-- Path R's counters into a table of the block's, which the run's start already gave every field,
-- so a game frame allocates nothing.
local function snapshot_path_r(out)
	local runtime = path_r_runtime()

	if runtime and out and type(runtime.dev_snapshot) == "function" then
		runtime.dev_snapshot(out)
	end
end

-- Path R's text counters for the frame (R2), from the Path R draw swap after its timed section,
-- for its attached element only, and only while a block records: the frame boundary commits them
-- with the frame. They are the runtime's own fields, which dev_snapshot copies as texts_drawn,
-- dps_reports, numbered_in_view, numbered_candidates and numbers_live
-- (Healthbars/scripts/mods/Healthbars/HealthbarsRuntime.lua:430-433, 494-496, 523, 526): read
-- directly, as dev_snapshot writes some thirty fields. Reads only, so nothing is allocated; 0 for a
-- Healthbars without them.
local function sample_r_texts(runtime)
	local run = B.run

	if not run or run.done or run.phase ~= "record" then
		return
	end

	acc.r_texts = runtime.n_texts or 0
	acc.r_dps = runtime.n_dps or 0
	acc.r_numbered_view = runtime.n_nc_view or 0

	local records = runtime.records
	local pool = records and records.num_pool

	acc.r_numbered = records and records.n_numc or 0
	acc.r_numbers = pool and pool.n_live or 0
end

-- Path R's status counters for the frame (R3), from the Path R draw swap after its timed section,
-- like sample_r_texts: the status slots of its last draw (records with slots drawn, their icons,
-- texts and the texts' characters), its poll lane and the records visible through an active
-- indicator alone, the runtime's and its records' own fields, which dev_snapshot copies as
-- grid_records, grid_icons, grid_texts, grid_glyphs, status_lane and status_only
-- (Healthbars/scripts/mods/Healthbars/HealthbarsRuntime.lua:418-421, 453-456, 522-525, 562, 568).
-- Reads only, so nothing is allocated; 0 for a Healthbars without them.
local function sample_r_grid(runtime)
	local run = B.run

	if not run or run.done or run.phase ~= "record" then
		return
	end

	acc.r_grid_records = runtime.n_grid_records or 0
	acc.r_grid_icons = runtime.n_grid_icons or 0
	acc.r_grid_texts = runtime.n_grid_texts or 0
	acc.r_grid_glyphs = runtime.n_grid_glyphs or 0

	local records = runtime.records

	acc.r_lane = records and records.n_lane or 0
	acc.r_status_only = records and records.n_gonly or 0
end

-- The content ids of a Healthbars marker's 16 status slots, each an icon (a texture pass, drawn
-- while its value is not nil) and a text (a text pass, drawn while it is not "")
-- (Healthbars/scripts/mods/Healthbars/HealthbarsLayout.lua:92-132;
-- tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua:330, 806-857). Made here, so a frame
-- builds no string.
local SLOT_ICON_IDS, SLOT_TEXT_IDS = {}, {}

for i = 1, 16 do
	SLOT_ICON_IDS[i] = "status_icon_" .. i
	SLOT_TEXT_IDS[i] = "status_stacks_" .. i
end

-- The world markers' status slots for the frame, from the _draw_markers swap after its timed
-- section, only while a block records: of each visible Healthbars marker (drawn, its widget visible
-- with an alpha above 0, as marker_counts counts them), the icons and texts its slot passes draw,
-- with the texts' characters. Reads only, so nothing is allocated.
local function sample_marker_slots(element)
	local run = B.run

	if not run or run.done or run.phase ~= "record" then
		return
	end

	local markers = healthbar_markers(element)
	local records, icons, texts, glyphs = 0, 0, 0, 0

	if markers then
		local icon_ids, text_ids = SLOT_ICON_IDS, SLOT_TEXT_IDS

		for i = 1, #markers do
			local marker = markers[i]
			local widget = marker.draw and marker.widget

			if widget and widget.visible ~= false and (widget.alpha_multiplier or 1) > 0 then
				local content = widget.content
				local drawn = icons + texts

				for slot = 1, 16 do
					if content[icon_ids[slot]] ~= nil then
						icons = icons + 1
					end

					local text = content[text_ids[slot]]

					if type(text) == "string" and text ~= "" then
						texts = texts + 1
						glyphs = glyphs + #text
					end
				end

				if icons + texts > drawn then
					records = records + 1
				end
			end
		end
	end

	acc.m_grid_records = records
	acc.m_grid_icons = icons
	acc.m_grid_texts = texts
	acc.m_grid_glyphs = glyphs
end

-- The status engine of the DoT and debuff indicators (HealthbarsStatus.lua), through the function
-- the marker template hands it out by (template.get_status): the registered template, or else a
-- live marker's copy, or else, while no Healthbars marker template is registered (Path R draws the
-- bars, or Healthbars is off), Path R's runtime's copy of that function (runtime.get_status,
-- Healthbars/scripts/mods/Healthbars/HealthbarsRuntime.lua:141-143). One engine, so its counters go
-- on across a renderer switch. Nil for a Healthbars without the engine.
local function marker_get_status()
	local element = world_markers()
	local templates = element and element._marker_templates
	local template = templates and templates[HB_TYPE]

	if not template then
		local markers = healthbar_markers(element)

		template = markers and markers[1] and markers[1].template
	end

	local get_status = template and template.get_status

	if type(get_status) ~= "function" then
		local runtime = path_r_runtime()

		get_status = runtime and rawget(runtime, "get_status")
	end

	return type(get_status) == "function" and get_status or nil
end

local function status_engine()
	local get_status = marker_get_status()

	return get_status and (get_status()) or nil
end

-- The layout's counters (HealthbarsLayout.lua's Layout.counters, the second value of
-- template.get_status): boss_writes, the boss bar indicator widgets written. Nil for a Healthbars
-- without them, and when status_engine is nil.
local function layout_counters()
	local get_status = marker_get_status()

	if not get_status then
		return nil
	end

	local _, layout = get_status()
	local counters = type(layout) == "table" and layout.counters

	return type(counters) == "table" and type(counters.boss_writes) == "number" and counters or nil
end

-- The boss bar writes so far into a table of the block's (see snapshot_status).
local function snapshot_boss(out)
	local counters = layout_counters()

	if out and counters then
		out.boss_writes = counters.boss_writes
	end
end

-- The engine's counters (HealthbarsStatus.lua: polls, buffs read, reads through a getter, settings
-- resolutions, percent formats).
local STATUS_COUNTERS = { "polls", "buffs_scanned", "fallbacks", "resolves", "percent_formats" }

-- The engine's counters into a table of the block's, which the run's start already gave every
-- field, so a game frame allocates nothing.
local function snapshot_status(out)
	local status = status_engine()
	local counters = status and status.counters

	if out and type(counters) == "table" then
		for i = 1, #STATUS_COUNTERS do
			local name = STATUS_COUNTERS[i]

			out[name] = counters[name]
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

-- The block's condition applies at the start of the next frame (queue_condition); the rest of this
-- frame still runs under the previous one, so it is dropped on top of the block's `drop` frames.
local function start_block(run, element)
	local block = run.plan[run.block_index]

	run.current = block
	queue_condition(block, run.block_index)
	run.phase = "drop"
	run.left = run.drop + 1
end

local function advance(run, element)
	if run.phase == "drop" then
		run.left = run.left - 1

		if run.left <= 0 then
			local alive = marker_counts(element)

			run.current.markers_at_start = alive
			snapshot_path_r(run.current.r_at_start)
			snapshot_status(run.current.status_at_start)
			snapshot_boss(run.current.boss_at_start)
			snapshot_numbers(run.current.numbers_at_start)
			snapshot_status_load(run.current.load_at_start)
			run.phase = "record"
			run.index = 1
		end
	elseif run.phase == "record" and run.index > run.frames then
		local current = run.current
		local alive, drawn, visible = marker_counts(element)

		snapshot_path_r(current.r_at_end)
		snapshot_status(current.status_at_end)
		snapshot_boss(current.boss_at_end)
		snapshot_numbers(current.numbers_at_end)
		snapshot_status_load(current.load_at_end)
		current.markers_at_end, current.drawn_at_end, current.visible_at_end = alive, drawn, visible
		B.results[#B.results + 1] = current
		run.current = nil
		run.block_index = run.block_index + 1

		if run.block_index > #run.plan then
			run.done = true

			queue_condition(run.final or {}, false)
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

	-- Attack reports written since the last boundary: the frame being committed.
	local write_index = ring_write_index()
	local last_index = B.ring_index

	B.ring_index = write_index

	if seen then
		acc.frame_ms = (dt or 0) * 1000

		if lua_stats then
			local _, _, _, _, gc_ms = lua_stats()

			acc.gc_ms = gc_ms or 0
		end

		if write_index and last_index then
			acc.ring = (write_index - last_index) % RING_SIZE
		end

		local run = B.run

		if run and not run.done and run.phase == "record" and run.index <= run.frames then
			record_frame(run)
		end
	end

	reset_acc()

	local run = B.run

	if run and not run.done then
		-- The element catches an error in its update and draw, also one of this harness, and then draws nothing.
		local runtime = path_r_runtime()
		local failures = runtime and runtime.n_failures or 0

		run.failures = run.failures or failures

		if failures > run.failures then
			run.done = true
			run.error = "the healthbar element stopped after an error (see the log)"
			queue_condition(run.final or {}, false)
		else
			advance(run, element)
		end
	end

	apply_knobs(element)
end

-- boss_force_writes: every shown boss bar indicator widget of the element is marked as not written
-- (content.healthbars_indicator_active = false), so Healthbars writes each again in this update, as
-- every frame before increment 8 did: PF-17's A/B on one build. The boss update swap calls it before
-- its timed region. A hidden widget is left alone: before increment 8 the writer skipped a bar with
-- nothing to show (hidden and still marked written), and a hide returns at once as it did then.
-- An upper bound of the cost before increment 8 all the same: each forced write also records the
-- state's shown baseline (Status.mark_shown) and the write's stamps, which that writer did not.
local function force_boss_writes(element)
	local groups = element._widget_groups

	if type(groups) ~= "table" then
		return
	end

	for i = 1, #groups do
		local group = groups[i]
		-- A shown widget is in its group; Healthbars parks a hidden one elsewhere, which this skips anyway.
		local widget = group and group.healthbars_indicators
		local content = widget and widget.visible == true and widget.content

		if content then
			content.healthbars_indicator_active = false
		end
	end
end

-- ---------------------------------------------------------------------------------------------
-- The timer recorder's frames (timer_rec, increment 14): from the Path R draw swap after its timed
-- section, once a frame for the attached element, while a section records. By then the frame's
-- gameplay update has updated the buffs and the HUD's update has polled the states and written
-- their slots (scripts/game_states/state_game.lua:426-431, 513; the draw walk follows every
-- element's update, scripts/managers/ui/ui_hud.lua:373-375, 427-429). Per watch, a harness enemy (its
-- Path R entry's status state, HealthbarsRecords.lua's by_unit and entry.status) or a boss bar (its
-- target's healthbars_vanilla_boss_indicator_state, HealthbarsCore.lua):
-- * every frame: the gameplay time and the frame's length; each watched entry's text when it
--   changed, which is the state's shown baseline (shown_on, shown_text: what the writer last wrote
--   into the slot, HealthbarsStatus.lua's Status.mark_shown, at each write of Path R's slot cache or
--   of the boss bar's widget); each source's appearance and removal (its stacking instance with
--   stacks, or none);
-- * at each poll of the state (its due-tick count, st.polls, moved; the first after a new state is
--   left out, as no earlier reading goes with it): the peer the engine followed (the harness's
--   peer, else the extension's _is_server), each watched entry's activity and engine value
--   (st.time), and each present source's stacks, duration progress, duration(), _start_time,
--   _next_interval_t, _finished, _infinite_duration_enabled and, of a source with hits
--   (HealthbarsRenewals.lua), the hit noted for it since the last poll (see hit_noted), if any, and until
--   when a removal keeps its hits from counting (st.hit_wait, HealthbarsStatus.lua). A poll that no
--   recorded one comes right before is marked `fresh`: its hits are the state's own (st.hits), as the
--   reference has not seen what led to them. A boss bar's hits are those of the frame before: its state
--   is polled in the boss element's update, before Healthbars' own element, which DMF appends to the
--   HUD's elements (scripts/managers/ui/ui_hud.lua:373-375), notes the frame's.
-- Reads only, into the columns timer_rec made, so nothing is allocated; a full column ends the
-- section. The in-game summary per watch and entry counts the frames in Time (s) that showed a
-- text, and those that showed "0", "" or "?": a smoke view; tests/Healthbars/tools/timer_check.lua
-- runs the checks on the dumped rows.
-- ---------------------------------------------------------------------------------------------

-- The own HUD's boss health element, or nil.
local function own_boss_element()
	local ui_manager = Managers.ui
	local hud = ui_manager and ui_manager:get_hud()

	return hud and hud:element("HudElementBossHealth")
end

-- The hits noted for state `st` by slot: of its own (st.hits) until the harness sees one noted.
local function noted_of(st)
	local noted = B.noted[st]

	if not noted then
		noted = {}

		for slot = 1, #st.hits do
			noted[slot] = st.hits[slot]
		end

		B.noted[st] = noted
	end

	return noted
end

-- The swap of HealthbarsRenewals.lua's note, while a section or the renewal log runs: keeps what it
-- wrote. st.hits alone does not tell: when a drain loses a stack the poll writes the end of its window
-- into it (HealthbarsStatus.lua's read_time), which is no hit, and can do so in the frame of a hit. An enemy
-- without a state (st nil) has no hits.
local function hit_noted(original, st, entry, t)
	if not st or not (B.timer.on or B.renewals.on) then
		return original(st, entry, t)
	end

	local noted, hits, before = noted_of(st), st.hits, B.before_note
	local n = #hits

	for slot = 1, n do
		before[slot] = hits[slot]
	end

	original(st, entry, t)

	for slot = 1, n do
		if hits[slot] ~= before[slot] then
			noted[slot] = hits[slot]
		end
	end
end

-- Ends the recording section, keeping its rows.
local function timer_stop(tr, reason)
	tr.on = false
	tr.stop_reason = reason
	tr.stopped_t = gameplay_clock() or false
end

-- One poll of watch w's state `st` in frame k (see above). Returns the column that is full, or nil.
local function timer_poll(tr, w, k, st, buff_extension, stacking)
	local p = tr.n_polls + 1

	if p > tr.cap_polls then
		return "polls"
	end

	local n_entries = tr.n_entries
	local row = tr.n_rows
	local watch, src_name, src_slot = tr.watch[w], tr.src_name, tr.src_slot
	local present, seen = watch.present, watch.seen
	-- What the poll could count from: a boss bar's, the frame before's.
	local noted = tr.n_slots > 0 and noted_of(st)
	local hits = watch.hits or noted
	local fresh = watch.fresh or st.polls ~= watch.polls + 1

	tr.p_frame[p], tr.p_w[p], tr.p_row[p], tr.p_fresh[p] = k, w, row + 1, fresh
	tr.p_peer[p] = B.peer or rawget(buff_extension, "_is_server") == true and "host" or "client"

	for s = 1, tr.n_src do
		if present[s] then
			local buff, slot = stacking[src_name[s]], src_slot[s]

			row = row + 1

			if row > tr.cap_rows then
				return "rows"
			end

			tr.r_src[row], tr.r_stacks[row] = s, buff:stack_count()
			tr.r_progress[row], tr.r_duration[row] = buff:duration_progress(), buff:duration() or false
			tr.r_start[row] = rawget(buff, "_start_time") or false
			tr.r_next[row] = rawget(buff, "_next_interval_t") or false
			tr.r_finished[row] = rawget(buff, "_finished") == true
			tr.r_paused[row] = rawget(buff, "_infinite_duration_enabled") == true

			local hit, wait = false, false

			if slot then
				if not fresh then
					hit = hits[slot] ~= seen[slot] and hits[slot]
				elseif noted[slot] == hits[slot] then
					hit = st.hits[slot]
				else
					-- A boss bar's, over which this frame's was noted already.
					hit = hits[slot]
				end

				seen[slot], wait = hits[slot], st.hit_wait[slot]
			end

			tr.r_hit[row], tr.r_wait[row] = hit, wait
		end
	end

	watch.fresh = false

	tr.p_rows[p] = row - tr.n_rows
	tr.n_rows = row

	local list, n, time = st.list, st.n, st.time
	local entry_index, pe_on, pe_time = tr.entry_index, tr.pe_on, tr.pe_time
	local base = (p - 1) * n_entries

	for e = 1, n_entries do
		local i = entry_index[e]
		local active = false

		for j = 1, n do
			if list[j] == i then
				active = true

				break
			end
		end

		pe_on[base + e], pe_time[base + e] = active, time[i]
	end

	tr.n_polls = p

	return nil
end

-- One frame's rows (see above). Returns the column that is full, or nil.
local function timer_rows(tr, runtime)
	local k = tr.n_frames + 1

	if k > tr.cap_frames then
		return "frames"
	end

	local now = gameplay_time()
	local last = tr.last_t

	tr.f_t[k], tr.f_dt[k] = now, last and now - last or 0
	tr.last_t, tr.n_frames = now, k

	local records = rawget(runtime, "records")
	local by_unit = records and records.by_unit
	local boss = tr.has_boss and own_boss_element()
	local targets = boss and rawget(boss, "_active_targets_array")
	local n_entries, n_src, src_name = tr.n_entries, tr.n_src, tr.src_name
	local entry_index, time_mode = tr.entry_index, tr.time_mode
	local s_frames, s_zero, s_empty, s_unknown = tr.s_frames, tr.s_zero, tr.s_empty, tr.s_unknown

	for w = 1, tr.n_watch do
		local watch = tr.watch[w]
		local unit, st = watch.unit, false

		if watch.bar then
			local target = targets and targets[watch.bar]

			unit = target and target.unit or false
			st = target and target.healthbars_vanilla_boss_indicator_state or false
		else
			local entry = by_unit and by_unit[unit]

			st = entry and entry.status or false
		end

		local buff_extension = unit and HEALTH_ALIVE[unit] and ScriptUnit.has_extension(unit, "buff_system")
		local stacking = buff_extension and rawget(buff_extension, "_stacking_buffs")
		local present = watch.present

		for s = 1, n_src do
			local buff = stacking and stacking[src_name[s]]
			local here = buff ~= nil and buff:stack_count() > 0

			if here ~= present[s] then
				local c = tr.n_trans + 1

				if c > tr.cap_trans then
					return "transitions"
				end

				tr.c_frame[c], tr.c_w[c], tr.c_s[c], tr.c_present[c] = k, w, s, here
				tr.n_trans = c
				present[s] = here
			end
		end

		if st ~= watch.st then
			watch.fresh = true
		end

		if st and st == watch.st and st.polls ~= watch.polls and stacking then
			local full = timer_poll(tr, w, k, st, buff_extension, stacking)

			if full then
				return full
			end
		end

		watch.st, watch.polls = st, st and st.polls or -1

		if watch.hits and st and tr.n_slots > 0 then
			local kept, noted = watch.hits, noted_of(st)

			for slot = 1, tr.n_slots do
				kept[slot] = noted[slot]
			end
		end

		local shown_on, shown_text = st and st.shown_on, st and st.shown_text
		local texts = watch.text
		local base = (w - 1) * n_entries

		for e = 1, n_entries do
			local i = entry_index[e]
			local text = shown_on and shown_on[i] and shown_text[i] or false

			if text ~= texts[e] then
				local c = tr.n_texts + 1

				if c > tr.cap_texts then
					return "texts"
				end

				tr.x_frame[c], tr.x_w[c], tr.x_e[c], tr.x_text[c] = k, w, e, text
				tr.n_texts = c
				texts[e] = text
			end

			if text and time_mode[e] then
				local q = base + e

				s_frames[q] = s_frames[q] + 1

				if text == "" then
					s_empty[q] = s_empty[q] + 1
				elseif text == "?" then
					s_unknown[q] = s_unknown[q] + 1
				elseif text == "0" or text == "~0" then
					s_zero[q] = s_zero[q] + 1
				end
			end
		end
	end

	return nil
end

-- ---------------------------------------------------------------------------------------------
-- The renewal log's frames (the renewals command, increment 14b): from the Path R draw swap too, once
-- a frame while it is on, by when the frame's buffs have updated and Healthbars has read the frame's
-- attack reports. On a host the real buff's _start_time moves at every renewal, so the log holds what
-- a client can't see beside what Healthbars takes for it with Status.set_peer("client"): per harness
-- enemy and source with a slot (HealthbarsRenewals.lua's SLOT; source s is slot s) a row when its stacks,
-- its _start_time or its last noted hit (hit_noted) changed, or a poll first counted from that hit:
-- { gameplay time, enemy, source, stacks, start, hit, counted }. counted: whether a poll has counted the
-- window from the hit: it was still the state's (no removal had ended its window), later than the start
-- in force, and no removal's wait (st.hit_wait) ran. Whether the stacks were at the source's silent
-- point, below which a running window counts from no hit, is the judge's to say.
-- The enemy's state is its Path R entry's, or for a boss without one its boss bar's
-- (Renewals.BOSS_STATES), whose poll comes before the frame's hits are noted. A row with source 0 says
-- that an enemy is followed from now (1) or no longer (0: dead, gone, or without this state); its rows
-- of the same frame are what it started with. It judges the hits, not the shown time: that counts from
-- the later of the hit and the copy's start, and here the copy is the host's buff. Every frame, not
-- every poll, as two hits between two polls would leave one row; reads only, into the columns the
-- command made, so nothing is allocated. Rows past the last are counted (lost).
-- tests/Healthbars/tools/timer_check.lua --renewals judges the dumped rows.
-- ---------------------------------------------------------------------------------------------

local function renewals_stop(rn, reason)
	rn.on = false
	rn.stop_reason = reason
	-- What the log saw last, not the clock at the stop: that may be a later game session's, which starts
	-- at 0 again (gameplay_init_step_timer.lua:32).
	rn.ended_t = rn.full_t or rn.last_t
end

local function renewals_row(rn, now, u, s, stacks, start, hit, counted)
	local r = rn.n_rows + 1

	if r > rn.cap_rows then
		rn.lost, rn.full_t = rn.lost + 1, rn.full_t or now

		return
	end

	rn.r_t[r], rn.r_unit[r], rn.r_s[r] = now, rn.index[u], s
	rn.r_stacks[r], rn.r_start[r], rn.r_hit[r] = stacks, start, hit
	rn.r_counted[r] = counted
	rn.n_rows = r
end

-- One frame's rows (see above). Returns why the log ends before this frame, or nil.
local function renewals_rows(rn, runtime)
	-- The clock the hits are dated by; nil as soon as Healthbars reads no report for them.
	local now = rn.report_time(true)

	if not now then
		return "no hit is noted any more (the peer or a display mode changed, or the game session ended)"
	elseif rn.last_t and now < rn.last_t then
		return "another game session began"
	end

	rn.last_t = now

	local records = rawget(runtime, "records")
	local by_unit, boss_states = records and records.by_unit, rn.boss_states
	local units, followed, n_src, src_name = rn.units, rn.followed, rn.n_src, rn.src_name
	local last_stacks, last_start, last_hit = rn.last_stacks, rn.last_start, rn.last_hit
	local last_counted, last_polls = rn.last_counted, rn.last_polls

	for u = 1, rn.n_units do
		local unit = units[u]
		local entry = by_unit and by_unit[unit]
		local own = entry and entry.status
		local st = own or boss_states[unit]
		local buff_extension = st and HEALTH_ALIVE[unit] and ScriptUnit.has_extension(unit, "buff_system")
		local stacking = buff_extension and rawget(buff_extension, "_stacking_buffs")
		local base = (u - 1) * n_src
		local first = false

		st = stacking and st or false

		if st ~= followed[u] then
			if followed[u] then
				renewals_row(rn, now, u, 0, 0, false, false, false)
			end

			if st then
				renewals_row(rn, now, u, 0, 1, false, false, false)
				first, last_polls[u] = true, st.polls
			end

			followed[u] = st

			for q = base + 1, base + n_src do
				last_stacks[q], last_start[q], last_hit[q], last_counted[q] = 0, false, false, false
			end
		end

		if st then
			local hits, hit_wait, noted = st.hits, st.hit_wait, noted_of(st)
			local polled = st.polls ~= last_polls[u]

			last_polls[u] = st.polls

			for s = 1, n_src do
				local buff, q = stacking[src_name[s]], base + s
				local stacks = buff and buff:stack_count() or 0
				local start = stacks > 0 and rawget(buff, "_start_time") or false
				-- A state used anew has no hits.
				local hit = hits[s] and noted[s] or false
				local new, before, counted = hit ~= last_hit[q], last_stacks[q], last_counted[q]
				local wait = hit_wait[s]

				if new then
					counted = false
				end

				if polled and hit and not counted and hits[s] == hit and start and hit > start and
					(own or not new) and (not wait or now >= wait) then
					counted = true
				end

				if stacks ~= before or start ~= last_start[q] or new or counted ~= last_counted[q] then
					renewals_row(rn, now, u, s, stacks, start, hit, counted)

					if not first then
						if start ~= last_start[q] and stacks > 0 and stacks <= before then
							rn.n_silent[s] = rn.n_silent[s] + 1
						end

						if hit and new then
							rn.n_hits[s] = rn.n_hits[s] + 1
						end
					end

					last_stacks[q], last_start[q], last_hit[q], last_counted[q] = stacks, start, hit, counted
				end
			end
		end
	end

	return nil
end

-- The Path R draw swap's call (see above): the renewal log's rows while it is on, and the frame's rows
-- while a section records. A full column or an error ends the section.
local function timer_frame(runtime)
	local rn = B.renewals

	if rn.on then
		local ok, problem = pcall(renewals_rows, rn, runtime)

		if not ok then
			renewals_stop(rn, "error: " .. tostring(problem))
		elseif problem then
			renewals_stop(rn, problem)
		end
	end

	local tr = B.timer

	if not tr.on then
		return
	end

	local ok, full = pcall(timer_rows, tr, runtime)

	if not ok then
		timer_stop(tr, "error: " .. tostring(full))
	elseif full then
		tr.full = full
		timer_stop(tr, "full: " .. full)
	end
end

-- ---------------------------------------------------------------------------------------------
-- The census's log (increment 14, step 7 of the timer session): what the server does with the buffs
-- of Healthbars' timed indicators on the harness's own enemies, through swaps of
-- MinionBuffExtension's methods (the census command installs them; class() copies a base class's
-- methods into the subclass, scripts/foundation/utilities/class.lua, so they go on the subclass):
-- 1 an rpc_add_buff sent (_add_rpc_synced_buff: one per stack added, minion_buff_extension.lua:
--   403-432), 2 an rpc_remove_buff sent (_remove_rpc_synced_buff and _remove_rpc_synced_buff_stacks,
--   :434-452), 3 a renewal at the stack cap (_check_max_stacks_cap returned false: the start moved
--   without an RPC, buff_extension_base.lua:614-644), 4 an applier's renewal
--   (refresh_duration_of_stacking_buff, :646-651, no RPC either), 5 add_duration_of_stacking_buff
--   (:653-657). Each event: the gameplay time, the start an add gave (in the future for a flamer's
--   burn), the enemy, the template, the stacks after it, and an add's burning-duration multiplier or
--   an add_duration's seconds. The counts per template keep the stacks at which renewals came: the
--   appliers' maxima. timer_check.lua runs the reference client model on the RPC stream (a client at
--   no latency) against the server's removals: the would-be client's shadow.
-- ---------------------------------------------------------------------------------------------

local CENSUS_COUNTS = { "rpc_adds", "rpc_removes", "cap_refreshes", "applier_refreshes", "add_durations" }

-- An event of kind 1-5 (see above) on `buff_extension`'s template `name`, while the census counts
-- and for a tracked template on a harness enemy. `value`: an add's multiplier or an add_duration's
-- seconds; `start`: an add's start time. Allocates only a new count of stacks.
local function census_event(buff_extension, name, kind, value, start)
	local census = B.census

	if not census.on then
		return
	end

	local s = census.tracked[name]
	local index = s and census.unit_index[rawget(buff_extension, "_unit")]

	if not index then
		return
	end

	local stacks = buff_extension:current_stacks(name)
	local counts = census.counts[name]
	local key = CENSUS_COUNTS[kind]

	counts[key] = counts[key] + 1

	if kind == 3 or kind == 4 then
		local at = counts.at

		at[stacks] = (at[stacks] or 0) + 1
	end

	local c = census.n_events + 1

	if c > census.cap_events then
		census.full = true

		return
	end

	census.e_t[c], census.e_start[c], census.e_unit[c], census.e_s[c] = gameplay_time(), start or false, index, s
	census.e_kind[c], census.e_stacks[c], census.e_value[c] = kind, stacks, value or false
	census.n_events = c
end

-- apply_pending stays for a UIManager.update swap of an older harness, which calls it alone.
B.impl = {
	frame_boundary = frame_boundary,
	frame_start = frame_start,
	apply_pending = apply_pending,
	sample_r_texts = sample_r_texts,
	sample_r_grid = sample_r_grid,
	sample_marker_slots = sample_marker_slots,
	force_boss_writes = force_boss_writes,
	timer_frame = timer_frame,
	hit_noted = hit_noted,
	census_event = census_event,
}

-- ---------------------------------------------------------------------------------------------
-- The large objective progress bar, shown with a stand-in objective (test tooling: the Psykhanium
-- has no objective with one)
-- ---------------------------------------------------------------------------------------------

-- The own HUD's objective progress bar element, or nil.
local function progress_bar_element()
	local ui_manager = Managers.ui
	local hud = ui_manager and ui_manager:get_hud()

	return hud and hud:element("HudElementObjectiveProgressBar")
end

-- A stand-in objective has what HudElementObjectiveProgressBar calls on an objective it shows, which
-- it calls unprotected inside the HUD's update: header() when it opens the bar, progression() and
-- ui_state() in every update
-- (scripts/ui/hud/elements/objective_progress_bar/hud_element_objective_progress_bar.lua:83, 130,
-- 148). large_progress_bar() is asked only of the mission's own objectives, when a new element
-- looks for open ones (:20-29), and the stand-in is never among them.
local ProgressStandIn = {
	header = function()
		return "Healthbars bench"
	end,
	progression = function(self)
		return self.progress
	end,
	ui_state = function()
		return "default"
	end,
}

ProgressStandIn.__index = ProgressStandIn

-- Closes the open stand-in, if any, in the element it was opened in
-- (event_objective_progress_bar_close, :99-113), and forgets it. The harness keeps the element and
-- the stand-in weakly (B.progress_bar), so a stand-in left in a destroyed element dies with it; an
-- element that is no longer the own HUD's is left alone. Returns what it did.
local function close_progress_bar()
	local open = B.progress_bar
	local element = open and open.element
	local objective = open and open.objective

	B.progress_bar = nil

	if not objective then
		return "none open"
	end

	if not element or element ~= progress_bar_element() then
		return "gone with its element"
	end

	local ok, err = pcall(element.event_objective_progress_bar_close, element, objective)

	return ok and "closed" or "close failed: " .. tostring(err)
end

-- open ~= false: shows the progress bar with a stand-in objective at `progress` (0 to 1, default
-- 0.5), through the own HUD's element's event_objective_progress_bar_open (:76-97), as the mission's
-- objective_progress_bar_open event does (mission_objective_base.lua:169-171) but for that element
-- only. One stand-in at a time: a second open is refused while the first is in the own HUD's
-- element. open = false closes it; remove closes it too.
local function progress_bar(open, progress)
	local element = progress_bar_element()

	if open == false then
		local closed = close_progress_bar()

		return { progress_bar = closed, active = element and rawget(element, "_is_active") }
	end

	if not element then
		return { error = "no objective progress bar HUD element" }
	end

	local current = B.progress_bar

	if current and current.objective then
		if current.element == element then
			return { error = "a stand-in progress bar is open: close it first ({ op = \"progress_bar\", open = false })" }
		end

		-- The element it was opened in is gone (a new HUD): it died with it.
		B.progress_bar = nil
	end

	local objective = setmetatable({ progress = math.max(0, math.min(tonumber(progress) or 0.5, 1)) }, ProgressStandIn)
	local ok, err = pcall(element.event_objective_progress_bar_open, element, objective)

	if not ok then
		return { error = tostring(err) }
	end

	B.progress_bar = setmetatable({ element = element, objective = objective }, { __mode = "v" })

	return { progress_bar = "open", progress = objective.progress, active = rawget(element, "_is_active") }
end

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
	B.swaps[#B.swaps + 1] = {
		owner = owner,
		label = label,
		key = key,
		original = original,
		wrapper = wrapper,
		version = SWAP_VERSION,
	}

	return label .. "." .. key .. ": installed"
end

-- Restores the swaps labelled `label` (every swap for nil), the last installed first, each only
-- while it still holds the harness's wrapper, and forgets them; a line per swap into `report`.
local function restore_swaps(label, report)
	for i = #B.swaps, 1, -1 do
		local swap = B.swaps[i]

		if label == nil or swap.label == label then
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

			table.remove(B.swaps, i)
		end
	end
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
			-- After the timed section: the status slots drawn, while a block records.
			B.impl.sample_marker_slots(self)
		end
	end)

	-- The boss health element: update and draw apart (both also in "boss"), and the memory allocated
	-- in them. Before its timed region the update keeps the renderer it was given (boss_names) and
	-- applies boss_force_writes.
	local boss = CLASS.HudElementBossHealth

	report[#report + 1] = install_swap(boss, "HudElementBossHealth", "update", function(original)
		return function(self, dt, t, ui_renderer, render_settings, input_service)
			B.boss_ui_renderer = ui_renderer

			if B.boss_force_writes then
				B.impl.force_boss_writes(self)
			end

			local h = QPC()
			local kb = collectgarbage("count")

			original(self, dt, t, ui_renderer, render_settings, input_service)

			kb = collectgarbage("count") - kb

			local ms = SINCE(h)

			acc.boss_upd = acc.boss_upd + ms
			acc.boss = acc.boss + ms
			acc.boss_kb = acc.boss_kb + kb
		end
	end)

	report[#report + 1] = install_swap(boss, "HudElementBossHealth", "draw", function(original)
		return function(self, dt, t, ui_renderer, render_settings, input_service)
			local h = QPC()
			local kb = collectgarbage("count")

			original(self, dt, t, ui_renderer, render_settings, input_service)

			kb = collectgarbage("count") - kb

			local ms = SINCE(h)

			acc.boss_drw = acc.boss_drw + ms
			acc.boss = acc.boss + ms
			acc.boss_kb = acc.boss_kb + kb
		end
	end)

	-- Attack reports are timed on the manager instance, not its class: Healthbars up to 998ccc2
	-- registers and switches its attack-report hook at runtime, and DMF finds that hook by the class
	-- field's current value (dmf/scripts/mods/dmf/modules/core/hooks.lua:397). Every call goes
	-- through the instance (scripts/utilities/attack/attack.lua:396, attack_report_manager.lua:157),
	-- and the wrapper reads the class field on each call, so later DMF hooks are timed too.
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
			version = SWAP_VERSION,
		}
		report[#report + 1] = "AttackReportManager instance.add_attack_result: installed"
	end

	-- Path R: its element calls the runtime's update and draw through the runtime table at every
	-- call (Healthbars/scripts/mods/Healthbars/HudElementHealthbarsOverhead.lua), and the table
	-- stays the same across HUDs and renderer switches, so the swaps go there. The draw sets
	-- n_drawn, the bars it drew.
	local runtime = path_r_runtime()

	if not runtime then
		report[#report + 1] = "Path R runtime: not found"
	else
		report[#report + 1] = install_swap(runtime, "Path R runtime", "update", function(original)
			return function(element, dt, t)
				local h = QPC()
				local kb = collectgarbage("count")

				original(element, dt, t)

				kb = collectgarbage("count") - kb
				acc.r_upd = acc.r_upd + SINCE(h)
				acc.kb = acc.kb + kb
			end
		end)

		report[#report + 1] = install_swap(runtime, "Path R runtime", "draw", function(original)
			return function(element, dt, t, ui_renderer, render_settings)
				local h = QPC()
				local kb = collectgarbage("count")

				original(element, dt, t, ui_renderer, render_settings)

				kb = collectgarbage("count") - kb
				acc.r_drw = acc.r_drw + SINCE(h)
				acc.kb = acc.kb + kb

				-- After the timed section: the bars and, while a block records, the texts and the
				-- status counters; while a timer section records, its rows.
				if element == runtime.attached then
					acc.r_drawn = runtime.n_drawn or 0
					B.impl.sample_r_texts(runtime)
					B.impl.sample_r_grid(runtime)
					B.impl.timer_frame(runtime)
				end
			end
		end)
	end

	-- Where a run's conditions are applied (queue_condition) and the numbers condition hits: the
	-- start of every frame, outside the HUD's element loops and every timed section.
	report[#report + 1] = install_swap(CLASS.UIManager, "UIManager", "update", function(original)
		return function(self, dt, t)
			B.impl.frame_start(t)

			return original(self, dt, t)
		end
	end)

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

	-- remove restores what a queued condition would have set.
	B.pending_condition, B.pending_block = nil, nil

	-- The timer session: the section stops (its rows stay for timer_dump), every hold and keyword
	-- pause ends, the census stops (its swaps go with the others below), the renewal log stops (its rows
	-- stay too) and the engine follows the buff extensions' own peer again.
	local tr = B.timer

	if tr.on then
		timer_stop(tr, "remove")
		report[#report + 1] = "timer_rec: stopped"
	end

	if B.n_holds > 0 then
		report[#report + 1] = "hold: released " .. B.n_holds
	end

	if B.n_pauses > 0 then
		report[#report + 1] = "pause_kw: ended " .. B.n_pauses
	end

	B.holds, B.n_holds, B.pauses, B.n_pauses = {}, 0, {}, 0

	if B.census.on then
		B.census.on = false
		report[#report + 1] = "census: off"
	end

	if B.renewals.on then
		renewals_stop(B.renewals, "remove")
		report[#report + 1] = "renewals: off"
	end

	if B.peer ~= nil then
		local engine = status_engine()
		local ok, err = pcall(function()
			return engine.set_peer(nil)
		end)

		report[#report + 1] = ok and "peer: back to the buff extensions' own" or
			"peer: NOT reset (" .. tostring(err) .. "); a reload of Healthbars resets it"
		B.peer = nil
	end

	if B.numbers.on then
		report[#report + 1] = "numbers: off"
	end

	numbers_off()

	-- The status condition: no more visits, Focus Target removed. The dots load's enemies whose DoTs
	-- ran out become killable again now; the others stay unkillable, as no frame checks them
	-- without the swaps, until an install's frames do or they are despawned.
	local sl = B.status_load

	if sl.on then
		local failed = status_off()

		report[#report + 1] = failed and "status: off; removing Focus Target failed: " .. failed or "status: off"
	end

	sl.ending_cursor = 0

	for _ = 1, sl.n_unkillable do
		status_ending(sl)
	end

	if sl.n_unkillable > 0 then
		report[#report + 1] = "status: enemies left unkillable while their DoTs run (despawn them): " .. sl.n_unkillable
	end

	if B.boss_force_writes then
		report[#report + 1] = "boss_force_writes: off"
	end

	B.boss_force_writes = false
	B.boss_ui_renderer = nil

	if B.progress_bar then
		report[#report + 1] = "progress bar stand-in: " .. close_progress_bar()
	end

	B.knob_sleep, B.knob_visible = false, false
	restore_max_distance()

	if B.path_r_knobs_set then
		set_path_r_knobs(false, false, false, false)
		report[#report + 1] = "Path R knobs: cleared"
	end

	-- The swaps go first: turning Healthbars back on syncs its hooks, which DMF finds by the
	-- swapped fields' values.
	restore_swaps(nil, report)

	if B.healthbars_toggled then
		set_healthbars_enabled(true)
	end

	if B.renderer_before then
		local ok, switched = pcall(set_renderer, B.renderer_before)

		if ok and switched then
			report[#report + 1] = "Healthbars renderer: back to " .. B.renderer_before
		else
			report[#report + 1] = "Healthbars renderer: NOT back to " .. B.renderer_before .. ", " ..
				(ok and "Healthbars is off" or tostring(switched))
		end

		B.renderer_before = nil
	end

	report[#report + 1] = "Healthbars update functions unwrapped: " .. unwrap_fn().unwrapped
	B.fn_wrappers, B.fn_orig_of = {}, {}
	B.frame_seen = nil
	B.ring_index = nil

	return report
end

-- ---------------------------------------------------------------------------------------------
-- Statistics
-- ---------------------------------------------------------------------------------------------

local function summarize(series, n, scale)
	local sorted, sum, min, max = {}, 0, math.huge, -math.huge

	for i = 1, n do
		local v = series[i] * scale

		sorted[i] = v
		sum = sum + v

		if v < min then
			min = v
		end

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
		min = min,
		max = max,
	}
end

local SCALE = {
	upd = 1000, calc = 1000, fn = 1000, drw = 1000, boss = 1000, boss_upd = 1000, boss_drw = 1000, atk = 1000,
	r_upd = 1000, r_drw = 1000, -- ms to µs
	fn_calls = 1, kb = 1, boss_kb = 1, gc_ms = 1, frame_ms = 1, r_drawn = 1, ring = 1,
	r_texts = 1, r_numbers = 1, r_numbered = 1, r_numbered_view = 1, r_dps = 1,
	r_grid_records = 1, r_grid_icons = 1, r_grid_texts = 1, r_grid_glyphs = 1, r_lane = 1, r_status_only = 1,
	m_grid_records = 1, m_grid_icons = 1, m_grid_texts = 1, m_grid_glyphs = 1,
}

-- Path R's text counters per recorded frame, by dev_snapshot's names: min, median and max (and the
-- texts' mean), from the block's stats.
local R_TEXT_COUNTERS = {
	{ "texts_drawn", "r_texts" },
	{ "numbers_live", "r_numbers" },
	{ "numbered_candidates", "r_numbered" },
	{ "numbered_in_view", "r_numbered_view" },
	{ "dps_reports", "r_dps" },
}

local function r_text_counters(stats)
	local counters = {}

	for i = 1, #R_TEXT_COUNTERS do
		local name, probe = R_TEXT_COUNTERS[i][1], R_TEXT_COUNTERS[i][2]
		local s = stats[probe]

		counters[name] = { min = s.min, median = s.median, max = s.max }
	end

	counters.texts_drawn.mean = stats.r_texts.mean

	return counters
end

-- The numbers condition's hits in the block's recorded frames: how many, per second, the Lua KB
-- allocated inside them in all and per hit, the frames that found the schedule behind, and the
-- skips by reason. Nil for a block without the condition.
local function numbers_summary(block, frames, frame_ms_mean)
	local at_start, at_end = block.numbers_at_start, block.numbers_at_end

	if not (block.numbers and at_start and at_end and at_start.hits and at_end.hits) then
		return nil
	end

	local hits, kb = at_end.hits - at_start.hits, at_end.kb - at_start.kb
	local seconds = frame_ms_mean * frames / 1000

	return {
		hits = hits,
		hits_per_s = seconds > 0 and hits / seconds or nil,
		kb = kb,
		kb_per_hit = hits > 0 and kb / hits or nil,
		late = at_end.late - at_start.late,
		skipped_guard = at_end.skipped_guard - at_start.skipped_guard,
		skipped_gone = at_end.skipped_gone - at_start.skipped_gone,
		skipped_aware = at_end.skipped_aware - at_start.skipped_aware,
		skipped_foreign = at_end.skipped_foreign - at_start.skipped_foreign,
	}
end

-- The status slots each renderer drew per recorded frame, and Path R's poll lane and records visible
-- through an indicator alone: min, median, max and mean, from the block's stats. 0 for a renderer
-- that did not draw the bars.
local GRID_PROBES = { "r_grid_records", "r_grid_icons", "r_grid_texts", "r_grid_glyphs", "r_lane", "r_status_only",
	"m_grid_records", "m_grid_icons", "m_grid_texts", "m_grid_glyphs" }

local function grid_counters(stats)
	local counters = {}

	for i = 1, #GRID_PROBES do
		local name = GRID_PROBES[i]
		local s = stats[name]

		counters[name] = { min = s.min, median = s.median, max = s.max, mean = s.mean }
	end

	return counters
end

-- Path R's status events per recorded frame, from its counters at the block's start and end: states
-- made, due ticks, burns, slot writes, promotions and windows a poll made, and the attack reports
-- it read. Nil without them (a Path R before R3, or none).
local R_STATUS_COUNTERS = { "status_states", "status_ticks", "status_burns", "status_repacks", "status_promotions",
	"status_windows", "reports" }

local function r_status_per_frame(at_start, at_end, frames)
	if not (at_start and at_end and at_start.status_ticks and at_end.status_ticks) or frames <= 0 then
		return nil
	end

	local out = {}

	for i = 1, #R_STATUS_COUNTERS do
		local name = R_STATUS_COUNTERS[i]

		out[name] = (at_end[name] - at_start[name]) / frames
	end

	return out
end

-- The status condition's work in the block's recorded frames: its load, enemies visited, stacks
-- added, refreshes at the count, skipped visits, late frames, visits that saw a health change (dots:
-- 0 once every enemy's health stays), and the Lua KB allocated inside the visits, in all and per
-- visit. Nil for a block without the condition.
local function status_load_summary(block)
	local at_start, at_end = block.load_at_start, block.load_at_end

	if not (block.status and at_start and at_end and at_start.visits and at_end.visits) then
		return nil
	end

	local visits, kb = at_end.visits - at_start.visits, at_end.kb - at_start.kb

	return {
		load = block.status,
		visits = visits,
		adds = at_end.adds - at_start.adds,
		refreshes = at_end.refreshes - at_start.refreshes,
		skipped_gone = at_end.skipped_gone - at_start.skipped_gone,
		late = at_end.late - at_start.late,
		health_changes = at_end.health_changes - at_start.health_changes,
		kb = kb,
		kb_per_visit = visits > 0 and kb / visits or nil,
	}
end

-- A table with something in it, or nil.
local function filled(t)
	return t and next(t) ~= nil and t or nil
end

-- The status engine's polls, buffs read and reads through a getter per recorded frame, from its
-- counters at the block's start and end; nil without the engine.
local function status_per_frame(at_start, at_end, frames)
	if not (at_start and at_end and at_start.polls and at_end.polls) or frames <= 0 then
		return nil
	end

	return {
		polls = (at_end.polls - at_start.polls) / frames,
		buffs_scanned = (at_end.buffs_scanned - at_start.buffs_scanned) / frames,
		fallbacks = (at_end.fallbacks - at_start.fallbacks) / frames,
	}
end

local function block_summary(block)
	local n = #block.data[1]
	local by_name = {}

	for p = 1, #PROBES do
		local series = block.data[p]

		-- A block an older harness recorded, without this probe: zeros.
		if not series then
			series = {}

			for i = 1, n do
				series[i] = 0
			end
		end

		by_name[PROBES[p]] = series
	end

	local total, calc_excl, r_total = {}, {}, {}

	for i = 1, n do
		total[i] = by_name.upd[i] + by_name.drw[i] + by_name.boss[i] + by_name.atk[i] + by_name.r_upd[i] +
			by_name.r_drw[i]
		calc_excl[i] = by_name.calc[i] - by_name.fn[i]
		r_total[i] = by_name.r_upd[i] + by_name.r_drw[i]
	end

	local stats = {
		total_us = summarize(total, n, 1000),
		calc_excl_us = summarize(calc_excl, n, 1000),
		r_us = summarize(r_total, n, 1000),
	}

	for p = 1, #PROBES do
		local name = PROBES[p]

		stats[name] = summarize(by_name[name], n, SCALE[name])
	end

	-- Path R's time per bar it drew: its update and draw over its bars, both as means of the block.
	local drawn = stats.r_drawn.mean
	-- And per text: the median of its update and draw over the median of the texts it drew.
	local texts = stats.r_texts.median
	local path_r = filled(block.r_at_start) ~= nil

	return {
		label = block.label,
		frames = n,
		markers_at_start = block.markers_at_start,
		markers_at_end = block.markers_at_end,
		drawn_at_end = block.drawn_at_end,
		visible_at_end = block.visible_at_end,
		r_at_start = filled(block.r_at_start),
		r_at_end = filled(block.r_at_end),
		status_at_start = filled(block.status_at_start),
		status_at_end = filled(block.status_at_end),
		status_per_frame = status_per_frame(block.status_at_start, block.status_at_end, n),
		boss_at_start = filled(block.boss_at_start),
		boss_at_end = filled(block.boss_at_end),
		boss_writes_per_frame = block.boss_at_start and block.boss_at_end and block.boss_at_start.boss_writes and
			block.boss_at_end.boss_writes and n > 0 and
			(block.boss_at_end.boss_writes - block.boss_at_start.boss_writes) / n or nil,
		r_us_per_drawn_bar = drawn > 0 and (stats.r_upd.mean + stats.r_drw.mean) / drawn or nil,
		r_text_counters = path_r and r_text_counters(stats) or nil,
		r_us_per_text = texts > 0 and stats.r_us.median / texts or nil,
		r_status_per_frame = r_status_per_frame(block.r_at_start, block.r_at_end, n),
		grid_counters = grid_counters(stats),
		numbers = numbers_summary(block, n, stats.frame_ms.mean),
		status_load = status_load_summary(block),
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
		list.r_drawn = list.r_drawn or {}
		list.r_drawn[#list.r_drawn + 1] = summary.stats.r_drawn
		list.r_texts = list.r_texts or {}
		list.r_texts[#list.r_texts + 1] = summary.stats.r_texts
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

		-- Path R's bars drawn: the mean of the block means, and the fewest in any frame (the R1
		-- gate keeps only blocks with enough bars drawn in every frame).
		local drawn_sum, drawn_min, texts_sum = 0, math.huge, 0

		for i = 1, n do
			local drawn = list.r_drawn[i]

			drawn_sum = drawn_sum + drawn.mean
			texts_sum = texts_sum + list.r_texts[i].mean

			if drawn.min < drawn_min then
				drawn_min = drawn.min
			end
		end

		conditions[label] = {
			blocks = n,
			total_us_mean = mean,
			total_us_median_of_medians = sum_median / n,
			total_us_stderr = n > 1 and math.sqrt(var / (n - 1) / n) or nil,
			r_drawn_mean = drawn_sum / n,
			r_drawn_min = drawn_min,
			-- Path R's texts drawn: the mean of the block means.
			r_texts_mean = texts_sum / n,
		}
	end

	return { blocks = blocks, conditions = conditions, run = B.run and {
		done = B.run.done, error = B.run.error, block_index = B.run.block_index, blocks = #B.run.plan,
	} or nil }
end

-- ---------------------------------------------------------------------------------------------
-- Scene: passive enemies on a grid in front of the camera (host only, e.g. the Psykhanium)
-- ---------------------------------------------------------------------------------------------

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

-- The numbers and status conditions' targets go with the harness's enemies: they stop, and the run
-- with them; the status condition removes its Focus Targets first, while the enemies are there.
local function stop_numbers_at_despawn()
	if B.numbers.on then
		numbers_stop(B.numbers, "numbers: the harness's enemies were despawned; stopped")
	end

	if B.status_load.on then
		status_stop("status: the harness's enemies were despawned; stopped")
	end
end

local function despawn()
	stop_numbers_at_despawn()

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

-- ---------------------------------------------------------------------------------------------
-- Boss bars: what the boss health elements show (read only), grudge marks for screenshots, and the
-- every-frame writes for PF-17's A/B
-- ---------------------------------------------------------------------------------------------

-- The boss health elements of the player's HUD and of the spectator HUD.
local function boss_elements()
	local ui_manager = Managers.ui
	local hud = ui_manager and ui_manager:get_hud()
	local spectator = ui_manager and rawget(ui_manager, "_spectator_hud")

	return hud and hud:element("HudElementBossHealth"), spectator and spectator:element("HudElementBossHealth")
end

-- Calls fn(bar, group_index, target, group) for each bar an element shows: bar i shows target i in
-- group (n > 1 and i + 1 or i), as its update and draw map them
-- (scripts/ui/hud/elements/boss_health/hud_element_boss_health.lua:266-273, 391-398).
local function each_boss_bar(element, fn)
	local targets = element and rawget(element, "_active_targets_array")
	local groups = element and rawget(element, "_widget_groups")

	if type(targets) ~= "table" or type(groups) ~= "table" then
		return
	end

	local n = #targets

	for i = 1, math.min(n, element._max_health_bars or 2) do
		local index = n > 1 and i + 1 or i

		fn(i, index, targets[i], groups[index])
	end
end

-- The slots of a boss bar indicator widget (Healthbars' boss_status_icon_<i> styles).
local function boss_slot_count(widget)
	local style = widget.style or {}
	local count = 0

	while style["boss_status_icon_" .. (count + 1)] do
		count = count + 1
	end

	return count
end

-- A Healthbars boss bar indicator widget: its name, node, marker (on-demand widgets), visible, active
-- flag, slot count, offset, and every placed slot's icon, text, position, icon size (the box's width;
-- smaller than 25 in a shrunk row) and font size (nil without the style or the size table). Slots
-- count as placed only while the widget holds a complete write (the active flag, which every pass
-- needs): a widget never written has the engine's placeholder material in every icon (UIWidget.init
-- gives a texture pass without a value one), and a write that threw may leave slots it never draws.
local function describe_indicators(widget)
	local content, style = widget.content or {}, widget.style or {}
	local slots = boss_slot_count(widget)
	local placed = {}

	for slot = 1, content.healthbars_indicator_active == true and slots or 0 do
		local icon, text = content["boss_status_icon_" .. slot], content["boss_status_stacks_" .. slot]

		if icon ~= nil or (text ~= nil and text ~= "") then
			local icon_style, text_style = style["boss_status_icon_" .. slot], style["boss_status_stacks_" .. slot]
			local offset = icon_style.offset or {}

			placed[#placed + 1] = { slot = slot, icon = icon, text = text, x = offset[1], y = offset[2],
				size = icon_style.size and icon_style.size[1], font = text_style and text_style.font_size }
		end
	end

	local offset = widget.offset

	return {
		name = widget.name,
		scenegraph_id = widget.scenegraph_id,
		dynamic = content.healthbars_dynamic,
		visible = widget.visible,
		active = content.healthbars_indicator_active,
		slot_count = content.healthbars_slot_count or slots,
		offset = offset and { offset[1], offset[2], offset[3] } or nil,
		placed = placed,
	}
end

-- The mark styles Healthbars moves below a top bar's name (8i): vanilla's three grudge mark labels
-- (scripts/ui/hud/elements/boss_health/hud_element_boss_health_definitions.lua:60-80, 218-220,
-- 399-401, 580-582) and Literal Blight Marks' icons.
local BOSS_MARK_IDS = { "grudge_mark_1", "grudge_mark_2", "grudge_mark_3", "lbm_icon_1", "lbm_icon_2", "lbm_icon_3" }

-- A top-line group's name and marks as Healthbars left them (8i; a group whose health widget is on
-- the health_bar node): the name style's offset y (name_y: -48 where vanilla puts it, 8 below the
-- bar), whether the update hook put the group in the layout with the name below the bar (under:
-- content.healthbars_marks_under), each mark style the widget has, with its offset y, the move
-- Healthbars applied to it (dy: healthbars_dy) and the y it wrote (written: healthbars_y), a label's
-- text (empty while its slot shows none) and an icon's visibility flag (shown), and the bottom of
-- Literal Blight Marks' lines the mover recorded (marks_bottom: content.healthbars_marks_bottom).
-- Healthbars' fields are absent before 8i, and while it moved nothing.
local function describe_top_group(entry, health)
	local content, style = health.content or {}, health.style or {}
	local name = style.text
	local marks = {}

	for i = 1, #BOSS_MARK_IDS do
		local id = BOSS_MARK_IDS[i]
		local mark = style[id]

		if mark then
			local offset = mark.offset
			local described = { id = id, y = offset and offset[2], dy = mark.healthbars_dy, written = mark.healthbars_y }

			if i > 3 then
				described.shown = content[id .. "_on"]
			else
				described.text = content[id]
			end

			marks[#marks + 1] = described
		end
	end

	entry.name_y = name and name.offset and name.offset[2]
	entry.under = content.healthbars_marks_under
	entry.marks = marks
	entry.marks_bottom = content.healthbars_marks_bottom
end

-- The move of an element's whole boss HUD (8i), from the record Healthbars keeps per element
-- (mod._boss_push_records): the push applied to its nodes (applied, in UI px), where it eases to
-- (target), whether another writer moved a node so that Healthbars leaves the element alone
-- (blocked), the reserved rows' top relative to the bar's centre at the last update (top_rel; nil
-- while nothing is reserved), whether the name-below layout was on then (under), the occupants the
-- record found in the element's HUD (false for one the HUD does not have: the compass with its
-- _show_compass and visibility, the progress bar with its _is_active, the spectator banner with its
-- visibility), and bottom: B, the lowest bottom of the occupants as Healthbars' own reader
-- (mod._boss_occupant_bottom) gives it now, at the HUD scale (render_scale: Hud.hud_scale(),
-- scripts/utilities/ui/hud.lua:5-13, the scale UIHud gives the element, ui_hud.lua:317-324).
-- { recorded = false } for an element without a record (no update since Healthbars loaded); nil for
-- a Healthbars without the records (before 8i).
local function describe_push(element, records, occupant_bottom)
	if type(records) ~= "table" then
		return nil
	end

	local record = records[element]

	if type(record) ~= "table" then
		return { recorded = false }
	end

	local visible = record.visible
	local shown = type(visible) == "table" and visible or {}
	local compass, progress, banner = record.compass, record.progress, record.banner
	local scale_ok, scale = pcall(function()
		return require("scripts/utilities/ui/hud").hud_scale()
	end)
	local render_scale = scale_ok and type(scale) == "number" and scale or nil
	local bottom, bottom_error

	if type(occupant_bottom) == "function" then
		local ok, value = pcall(occupant_bottom, record, { scale = render_scale })

		if ok then
			bottom = value
		else
			bottom_error = tostring(value)
		end
	end

	return {
		recorded = true,
		applied = record.applied,
		target = record.target,
		blocked = record.blocked,
		top_rel = record.top_rel,
		under = record.under,
		occupants = {
			compass = type(compass) == "table" and
				{ show = rawget(compass, "_show_compass"), visible = shown.HudElementPlayerCompass } or false,
			progress = type(progress) == "table" and { active = rawget(progress, "_is_active") } or false,
			banner = type(banner) == "table" and { visible = shown.HudElementSpectatorText } or false,
		},
		bottom = bottom,
		bottom_error = bottom_error,
		render_scale = render_scale,
	}
end

local function describe_boss_element(element)
	local targets = rawget(element, "_active_targets_array") or {}
	local queued = rawget(element, "_queued_targets") or {}
	local groups = rawget(element, "_widget_groups") or {}
	local bars, group_list = {}, {}
	-- Healthbars keeps an indicator widget that shows nothing out of its group (Healthbars.lua,
	-- parked_boss_indicators); nil before that build.
	local healthbars = get_mod("Healthbars")
	local parked = healthbars and rawget(healthbars, "_boss_parked_indicators")
	-- The move's records and occupant reader (8i); nil before.
	local records = healthbars and rawget(healthbars, "_boss_push_records")
	local occupant_bottom = healthbars and rawget(healthbars, "_boss_occupant_bottom")
	-- Bars 3 to 6's push below the top bars' marks (8h), from Healthbars' persistent table of pushed
	-- groups (Healthbars.lua, boss_pushed_groups). Read only from a Healthbars with the move's
	-- records, which has that table, so that an older one is not given one.
	local pushed

	if type(records) == "table" and type(healthbars.persistent_table) == "function" then
		local ok, value = pcall(healthbars.persistent_table, healthbars, "boss_pushed_groups")

		pushed = ok and type(value) == "table" and value or nil
	end

	each_boss_bar(element, function(bar, index, target)
		local breed = target.breed
		local state = target.healthbars_vanilla_boss_indicator_state

		bars[bar] = {
			group = index,
			unit = tostring(target.unit),
			breed = breed and breed.name,
			encounter_id = target.encounter_id,
			alive = ALIVE[target.unit] ~= nil,
			indicators = state and state.n or nil,
			-- The name's width Healthbars measured for a top bar's adaptive layout (HealthbarsCore.lua,
			-- measure_boss_name; -1: not measurable); nil before it measured, or before that build.
			name_width = target.healthbars_name_width,
		}
	end)

	for index = 1, #groups do
		local group = groups[index]
		local names = {}

		for name in pairs(group or {}) do
			names[#names + 1] = name
		end

		table.sort(names)

		local in_group = group and group.healthbars_indicators
		local widget = in_group or (group and type(parked) == "table" and parked[group]) or nil
		local health = group and group.health
		local node = type(health) == "table" and health.scenegraph_id or nil
		local entry = {
			group = index,
			widgets = names,
			indicators = widget and describe_indicators(widget) or nil,
			parked = widget ~= nil and in_group == nil or nil,
			node = node,
		}

		-- The top line (bars 1 and 2, and other mods' copies on that node) and bars 3 to 6.
		if node == "health_bar" then
			describe_top_group(entry, health)
		elseif node == "extra_anchor_center" and pushed then
			entry.push = pushed[group] or 0
		end

		group_list[index] = entry
	end

	return {
		active = rawget(element, "_is_active"),
		max_bars = element._max_health_bars,
		targets = #targets,
		queued = #queued,
		bars = bars,
		groups = group_list,
		push = describe_push(element, records, occupant_bottom),
	}
end

-- Per live boss health element, its bars (target, breed, the state's indicator count) and every
-- group (its widgets, and Healthbars' indicator widget described). Reads only.
local function boss_dump()
	local own, spectator = boss_elements()
	local healthbars = get_mod("Healthbars")
	local tracked = healthbars and rawget(healthbars, "_boss_health_element")

	return {
		own = own and describe_boss_element(own) or nil,
		spectator = spectator and describe_boss_element(spectator) or nil,
		tracked = tracked == nil and "none" or tracked == own and "own" or tracked == spectator and "spectator" or
			"other",
		force_writes = B.boss_force_writes == true,
	}
end

-- Per bar of the HUD's boss health element, the boss name as drawn and its size from
-- UIRenderer.text_size with the name style's own font, size and text options
-- (scripts/managers/ui/ui_renderer.lua:1118-1149, ui_fonts.lua:55-63), in the box of the widget's
-- node, and min_x, the x where the drawn text starts in that box (text_size's third value), so a
-- centred name shows min_x = (box width - width) / 2. The text is the health widget's content.text,
-- which the element sets to the target's name with a leading space (hud_element_boss_health.lua:174,
-- 280). Widths only: the glyphs' top comes from screenshots. Uses the renderer the boss update was
-- last given (install, then a frame). Reads only.
local function boss_names()
	local ui_renderer = B.boss_ui_renderer

	if not ui_renderer then
		return { error = "no renderer yet: install, then let the boss element update" }
	end

	local own = boss_elements()

	if not own then
		return { error = "no boss health HUD element" }
	end

	local UIRenderer = require("scripts/managers/ui/ui_renderer")
	local UIFonts = require("scripts/managers/ui/ui_fonts")
	local scenegraph = rawget(own, "_ui_scenegraph")
	local names = {}

	each_boss_bar(own, function(bar, index, target, group)
		local health = group and group.health
		local style = health and health.style and health.style.text
		local text = health and health.content and health.content.text
		local entry = { bar = bar, group = index, breed = target.breed and target.breed.name, text = text }

		if style and type(text) == "string" then
			local node = scenegraph and health.scenegraph_id and scenegraph[health.scenegraph_id]
			local size = node and node.size
			local box = size and { size[1], size[2] } or nil
			local options = UIFonts.get_font_options_by_style(style, {})
			local ok, width, height, min = pcall(UIRenderer.text_size, ui_renderer, text, style.font_type,
				style.font_size, box, options)

			entry.font_type, entry.font_size = style.font_type, style.font_size
			entry.text_horizontal_alignment = style.text_horizontal_alignment
			entry.text_vertical_alignment = style.text_vertical_alignment
			entry.box = box
			entry.offset = style.offset and { style.offset[1], style.offset[2] } or nil

			if ok then
				entry.width, entry.height = width, height

				-- The extents' min, a Vector3 read at once (the engine's own text_size reads it so,
				-- ui_renderer.lua:1144).
				if min ~= nil then
					entry.min_x = (Vector3.to_elements(min))
				end
			else
				entry.error = tostring(width)
			end
		end

		names[#names + 1] = entry
	end)

	return { renderer_scale = ui_renderer.scale, names = names }
end

-- Adds the buffs of the first `count` (1 to 3) base grudge mark templates
-- (scripts/settings/boss/grudge_marks/base_grudge_marks_templates.lua, those in use with a buff
-- template) to the boss of bar `bar` of the HUD's boss health element, through its buff extension's
-- add_internally_controlled_buff, as the game applies them (grudge_marks_utils.lua:243-249). The
-- bar then shows that many marks. Host only, for screenshots in the Psykhanium; the buffs act as in
-- a mission. Buffs already there are not added again.
local function boss_grudge(bar, count)
	local own = boss_elements()
	local target

	bar = bar or 1
	count = math.max(1, math.min(count or 1, 3))
	each_boss_bar(own, function(i, _, bar_target)
		if i == bar then
			target = bar_target
		end
	end)

	if not target then
		return { error = "no boss on bar " .. tostring(bar) }
	end

	local buff_extension = ScriptUnit.has_extension(target.unit, "buff_system")

	if not buff_extension or type(buff_extension.add_internally_controlled_buff) ~= "function" then
		return { error = "the boss has no buff extension that takes buffs (host only)" }
	end

	local templates = require("scripts/settings/boss/grudge_marks/base_grudge_marks_templates")
	local BuffTemplates = require("scripts/settings/buff/buff_templates")
	local t = gameplay_time()
	local marks, added = {}, {}

	for i = 1, #templates do
		local template = templates[i]
		local name = template.buff_name

		if #marks < count and template.set ~= "not_in_use" and BuffTemplates[name] then
			marks[#marks + 1] = name

			if not buff_extension:has_buff_using_buff_template(name) then
				local ok, err = pcall(buff_extension.add_internally_controlled_buff, buff_extension, name, t)

				if not ok then
					return { error = tostring(err), marks = marks, added = added }
				end

				added[#added + 1] = name
			end
		end
	end

	return { bar = bar, marks = marks, added = added }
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

-- Each timed loop makes CALL_COST_CALLS calls inside the exec's one frame, a text loop or a status
-- icon loop CALL_COST_TEXT_CALLS. All loops run CALL_COST_ROUNDS times, interleaved, and the median
-- round counts. The median of an empty loop of the same length is subtracted, so a value is one
-- call plus its Lua glue, in µs. The text and status icon loops are shorter so that one probe frame
-- draws at most 6,000 of them, as many as its texts before the status grid's were added: 14 texts
-- (TEXT_CASES and STATUS_TEXT_CASES) and 2 icons (STATUS_ICONS) x 125 calls x 3 rounds, about
-- 15,000 glyphs. The frame's draw calls stay at 30,000 with the 24,000 rects and end caps.
-- 125 calls still take 30 to 600 µs at 0.25 to 4.5 µs a call, far above the clock's resolution
-- (about 1 µs).
local CALL_COST_CALLS = 2000
local CALL_COST_TEXT_CALLS = 125
local CALL_COST_ROUNDS = 3
local CAP_MATERIAL = "content/ui/materials/bars/simple/end"
local HEALTH_BAR_LOGIC = "scripts/ui/hud/elements/hud_health_bar_logic"
local UI_FONT_SETTINGS = "scripts/managers/ui/ui_font_settings"
local UI_FONTS = "scripts/managers/ui/ui_fonts"
local DEFAULT_PASS_STYLES = "scripts/ui/default_pass_styles"
local HUD_UTILITY = "scripts/utilities/ui/hud"

-- The texts the probe draws with Gui2.slug_text, as Healthbars' logic pass draws them: name, text,
-- font size in px, alpha. A two-digit damage number at its default size, 17, and at 56.4, the
-- newest number's size when its expand starts ((17 + 30) * 1.2), each as a number, which is how
-- the pass hands it over, and as a string; a label of 10 glyphs and a DPS report at 14.4; the empty
-- string; and a number in its last frame at 60 fps, where the shrink factor is 1 - (3 + 1/60 - 2) =
-- -1/60, so its size and alpha are below 0
-- (tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua:150-173, 452, 525-558, 573).
local TEXT_CASES = {
	{ "text_number_17", 42, 17, 255 },
	{ "text_number_56", 42, 56.4, 255 },
	{ "text_string_17", "42", 17, 255 },
	{ "text_string_56", "42", 56.4, 255 },
	{ "text_label", "Unyielding", 14.4, 255 },
	{ "text_dps", "123 DPS", 14.4, 255 },
	{ "text_empty", "", 14.4, 255 },
	{ "text_negative", 42, -17 / 60, -255 / 60 },
}

-- The status grid's texts, as the world markers' text passes draw a slot's stacks or percent: name,
-- text, font size in UI units (times the HUD scale when drawn), centred (else right and bottom),
-- and what is left out of the pass's options ("shadow", or "alignment" for both alignment keys),
-- to split their parts. Stacks at the default 14, a percent centred at 11 and one of four glyphs
-- at 9 (Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua:68-71, 2094-2127;
-- HealthbarMarker.lua:806-857).
local STATUS_TEXT_CASES = {
	{ "status_text_3", "3", 14, false },
	{ "status_text_16", "16", 14, false },
	{ "status_text_35", "35%", 11, true },
	{ "status_text_100", "100%", 9, true },
	{ "status_text_16_no_shadow", "16", 14, false, "shadow" },
	{ "status_text_16_no_alignment", "16", 14, false, "alignment" },
}

-- The status icons the probe draws, keys of Healthbars' mod.textures: a DoT's and a debuff's
-- (Healthbars/scripts/mods/Healthbars/Healthbars.lua:53-69).
local STATUS_ICONS = { "bleed", "brittleness" }

-- The status texts' colour, HealthbarsStatus.lua's yellow (ARGB, HealthbarsStatus.lua:75).
local STATUS_TEXT_COLOR = { 255, 255, 255, 0 }

-- The label of a resistant enemy's armour type, which the world markers localize in every frame
-- (HealthbarMarker.lua:186-193, 225-236).
local LABEL_LOC_KEY = "loc_glossary_armour_type_resistant"

-- A copy of template.bar_settings in Healthbars/scripts/mods/Healthbars/HealthbarsCore.lua.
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

	local n, n_text = CALL_COST_CALLS, CALL_COST_TEXT_CALLS
	local names, loops, lengths, skipped = {}, {}, {}, {}

	-- calls: the loop's length, n unless given.
	local function add(name, loop, calls)
		names[#names + 1] = name
		loops[#loops + 1] = loop
		lengths[#lengths + 1] = calls or n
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

	-- A slot of the status grid on screen, 140 px below the top: the place and the box the world
	-- markers' icon and text passes of a slot both draw at, 25 x 25 UI units centred on the same
	-- place (HealthbarMarker.lua:806-857), scaled by Gui.scale_vector3 to the scale of the world
	-- markers' renderer, the HUD scale (scripts/ui/hud/hud_elements_player.lua:276-279;
	-- scripts/managers/ui/ui_hud.lua:317-324; scripts/managers/ui/ui_passes.lua:132-133, 787-792).
	local hud_scale = require(HUD_UTILITY).hud_scale()
	local slot_position, slot_size = Vector3(20, 140, 999), Vector3(25 * hud_scale, 25 * hud_scale, 0)

	add("empty", function()
		for _ = 1, n do
		end
	end)
	add("empty_text", function()
		for _ = 1, n_text do
		end
	end, n_text)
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

	-- The two calls the world markers make per pass besides Vector3 and Color: the size of each
	-- pass (scripts/managers/ui/ui_widget.lua:655) and the scaling of its position and size, twice a
	-- pass (scripts/managers/ui/ui_passes.lua:132-133, 787-792).
	local Vector2_new, scale_vector3 = Vector2, Gui.scale_vector3

	add("vector2", function()
		for _ = 1, n do
			local _ = Vector2_new(25, 25)
		end
	end)
	add("scale_vector3", function()
		for _ = 1, n do
			local _ = scale_vector3(slot_position, hud_scale)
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

	-- Gui2.bitmap of a status icon at the slot's place and size, white, with the options
	-- UIRenderer.script_draw_bitmap gives the HUD's draws: material flags 0, the colour, no render
	-- pass and no pixel snap (scripts/managers/ui/ui_renderer.lua:201-258). The materials are
	-- Healthbars' own, whose packages it holds from its load (Healthbars.lua:31-51), as its bars
	-- draw them; without its textures table the icons are skipped.
	local healthbars = get_mod("Healthbars")
	local textures = healthbars and rawget(healthbars, "textures")
	local icon_options = { color = Color_create(255, 255, 255, 255), snap_pixel_positions = false }

	for i = 1, #STATUS_ICONS do
		local name = "status_icon_" .. STATUS_ICONS[i]
		local material = type(textures) == "table" and textures[STATUS_ICONS[i]]

		if type(material) == "string" then
			add(name, function()
				for _ = 1, n_text do
					Gui2_bitmap(gui, material, 0, slot_position, slot_size, icon_options)
				end
			end, n_text)
		else
			skipped[name] = "no Healthbars texture"
		end
	end

	-- Gui2.slug_text as Healthbars' logic pass reaches it through UIRenderer.draw_text on the HUD
	-- renderer: the pass style's font (UIFontSettings.nameplates, HealthbarMarker.lua:672-698) with
	-- its path array and render flags from the font manager (scripts/managers/ui/ui_fonts.lua:11-13),
	-- the pass's box of 600 x 6, and the option keys UIRenderer.script_draw_text writes
	-- (scripts/managers/ui/ui_renderer.lua:419-431) with the HUD's values: material flags 0, as
	-- UIWidget leaves them (scripts/managers/ui/ui_widget.lua:344-367), the font's flags without
	-- Gui.RenderPass and no render pass, as the HUD renderer has neither (B0's hud_render_pass), the
	-- colour, and no pixel snap (ui_renderer.lua:17, 413-417). Each text is on screen, 100 px below
	-- the top of the screen.
	local font_manager = Managers.font
	local font_data = font_manager and font_manager:data_by_type(require(UI_FONT_SETTINGS).nameplates.font_type)

	if font_data then
		local Gui2_slug_text = Gui2.slug_text
		local font, flags = font_data.path, font_data.render_flags or 0
		local text_position, box = Vector3(20, 100, 999), Vector3(600, 6, 0)

		for i = 1, #TEXT_CASES do
			local case = TEXT_CASES[i]
			local text, font_size = case[2], case[3]
			local options = {
				material_flags = 0,
				flags = flags,
				color = Color_create(case[4], 255, 255, 255),
				snap_pixel_positions = false,
			}

			add(case[1], function()
				for _ = 1, n_text do
					Gui2_slug_text(gui, text, font, font_size, text_position, box, options)
				end
			end, n_text)
		end

		-- The status grid's texts as the world markers' text pass draws them (the same font,
		-- HealthbarMarker.lua:701-702, 843): the options of the pass's style, DefaultPassStyles.text
		-- with the pass's alignments (scripts/ui/default_pass_styles.lua:237-242;
		-- scripts/managers/ui/ui_widget.lua:186-196), through the game's own
		-- UIFonts.get_font_options_by_style (scripts/managers/ui/ui_passes.lua:746-747), then
		-- UIRenderer.script_draw_text's keys with the HUD's values as above; the font size times the
		-- HUD scale, at least 1 (ui_passes.lua:781-783); the slot's place and box.
		local UIFonts, text_style = require(UI_FONTS), require(DEFAULT_PASS_STYLES).text
		local yellow = STATUS_TEXT_COLOR

		for i = 1, #STATUS_TEXT_CASES do
			local case = STATUS_TEXT_CASES[i]
			local text, font_size, centred, left_out = case[2], math.max(case[3] * hud_scale, 1), case[4], case[5]
			local options = UIFonts.get_font_options_by_style({
				line_spacing = text_style.line_spacing,
				character_spacing = text_style.character_spacing,
				drop_shadow = text_style.drop_shadow,
				text_horizontal_alignment = centred and "center" or "right",
				text_vertical_alignment = centred and "center" or "bottom",
			}, {})

			options.material_flags = 0
			options.flags = flags
			options.color = Color_create(yellow[1], yellow[2], yellow[3], yellow[4])
			options.snap_pixel_positions = false

			if left_out == "shadow" then
				options.shadow = nil
			elseif left_out == "alignment" then
				options.horizontal_alignment, options.vertical_alignment = nil, nil
			end

			add(case[1], function()
				for _ = 1, n_text do
					Gui2_slug_text(gui, text, font, font_size, slot_position, slot_size, options)
				end
			end, n_text)
		end
	else
		for i = 1, #TEXT_CASES do
			skipped[TEXT_CASES[i][1]] = "no font data"
		end

		for i = 1, #STATUS_TEXT_CASES do
			skipped[STATUS_TEXT_CASES[i][1]] = "no font data"
		end
	end

	-- Localize is a Lua function that answers from the localization manager's string cache after
	-- the first call (scripts/managers/localization/localization_manager.lua:125-127, 245-250).
	local localize = rawget(_G, "Localize")

	if localize then
		add("localize", function()
			for _ = 1, n do
				local _ = localize(LABEL_LOC_KEY)
			end
		end)
	else
		skipped.localize = "no Localize"
	end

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

	-- The two empty loops come first, one per length.
	local empty_ms = { [n] = median_of(samples[1], CALL_COST_ROUNDS), [n_text] = median_of(samples[2], CALL_COST_ROUNDS) }
	local us = {}

	for i = 3, #loops do
		local calls = lengths[i]

		us[names[i]] = round_us((median_of(samples[i], CALL_COST_ROUNDS) - empty_ms[calls]) * 1000 / calls)
	end

	local kb = collectgarbage("count")

	for _ = 1, n do
		logic:update(0.016, t, 0.5)
	end

	-- Read before the reply table exists, which would count otherwise.
	kb = collectgarbage("count") - kb

	return {
		calls = n,
		text_calls = n_text,
		rounds = CALL_COST_ROUNDS,
		empty_us = empty_ms[n] * 1000 / n,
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
-- The timer session's commands (increment 14; tests/Healthbars/bench/README.md, "Protocol:
-- increment 14, timers (D1)"). Their work in the frame is in the sections above: holds, pauses and
-- the census's clock at the frame's start, the recorder's rows in the Path R draw swap, the census's
-- events in its swaps. Commands allocate freely; the frames do not.
-- ---------------------------------------------------------------------------------------------

-- The commands, made in a block whose locals end with it (the main chunk is close to Lua's 200
-- locals): timer_rec, timer_dump, hold, pause_kw, peer, glyphs, census, renewals, and timer_status for
-- status.
local timer_commands = {}

do
	-- What a section's or the census's header keeps of a template: the BuffTemplates fields the timer
	-- model reads (tests/Healthbars/support/timer_reference.lua's Ref.facts), the refresh flags a
	-- client's copy follows (buff_extension_base.lua:484-517), and `pause` for a template with
	-- conditional_infinite_duration_func.
	local function timer_template(name, template)
		if type(template) ~= "table" then
			return { name = name, missing = true }
		end

		local interval = template.interval

		if type(interval) == "table" then
			interval = { interval[1], interval[2] }
		end

		return {
			name = name,
			class_name = template.class_name or false,
			duration = template.duration or false,
			interval = interval or false,
			interval_stack_removal = template.interval_stack_removal == true,
			max_stacks = template.max_stacks or false,
			max_stacks_cap = template.max_stacks_cap or false,
			refresh_duration_on_stack = template.refresh_duration_on_stack == true,
			refresh_start_time_on_stack = template.refresh_start_time_on_stack == true,
			refresh_duration_on_stacks_increased = template.refresh_duration_on_stacks_increased == true,
			pause = template.conditional_infinite_duration_func ~= nil,
		}
	end

	-- The status engine and HealthbarsRenewals.lua's module (the third value of template.get_status), or
	-- nil for a Healthbars without them.
	local function engine_and_renewals()
		local get_status = marker_get_status()

		if not get_status then
			return nil, nil
		end

		local engine, _, rules = get_status()

		return engine, type(rules) == "table" and type(rules.SLOT) == "table" and rules or nil
	end

	-- The swap behind hit_noted, for timer_rec and renewals: installed when the first of them starts
	-- (returns why it can't be, or nil), restored when the last is stopped by its command or by remove.
	-- One that ended by itself leaves it in, where it only passes the calls on.
	local NOTE_LABEL = "HealthbarsRenewals"

	local function watch_notes(rules)
		if not (B.timer.on or B.renewals.on) then
			restore_swaps(NOTE_LABEL, {})
			B.noted = setmetatable({}, { __mode = "k" })
		end

		local report = install_swap(rules, NOTE_LABEL, "note", function(original)
			return function(st, entry, t)
				return B.impl.hit_noted(original, st, entry, t)
			end
		end)

		return rules.note ~= (find_swap(rules, "note") or {}).wrapper and report or nil
	end

	local function unwatch_notes()
		if not (B.timer.on or B.renewals.on) then
			restore_swaps(NOTE_LABEL, {})
		end
	end

	-- The status engine's timed indicators: its registry's entries with a `time` (HealthbarsStatus.lua),
	-- all or those `ids` names, in registry order. Each with its kind ("min": the soonest of its windows,
	-- "max": until its last drain ends), its display mode now and whether that shows Time (s), and its
	-- sources as indexes into `sources` (timer_template each). Raises for an id without a time.
	local function timer_entries(engine, ids)
		local registry = engine.REGISTRY
		local healthbars = get_mod("Healthbars")
		local templates = require("scripts/settings/buff/buff_templates")
		local entries, sources, source_of, wanted = {}, {}, {}, nil

		if ids then
			wanted = {}

			for i = 1, #ids do
				wanted[ids[i]] = true
			end
		end

		for i = 1, #registry do
			local entry = registry[i]

			if entry.time and (not wanted or wanted[entry.id]) then
				local mode = entry.mode and (healthbars:get(entry.mode[1]) or entry.mode[2])
				local text = mode ~= nil and entry.text[mode] or entry.text._
				local list = {}

				for k = 1, #entry.sources do
					local name = entry.sources[k][1]
					local s = source_of[name]

					if not s then
						s = #sources + 1
						source_of[name] = s
						sources[s] = timer_template(name, templates[name])
					end

					list[k] = s
				end

				entries[#entries + 1] = { id = entry.id, index = i, kind = entry.time == "drain" and "max" or "min",
					mode = mode or false, time_mode = text == "time", sources = list }

				if wanted then
					wanted[entry.id] = nil
				end
			end
		end

		local missing = wanted and next(wanted)

		if missing then
			error("not a timed indicator: " .. tostring(missing), 0)
		end

		return entries, sources, source_of
	end

	-- The index of `unit` in the harness's list, or nil.
	local function harness_index(unit)
		for i = 1, #B.units do
			if B.units[i] == unit then
				return i
			end
		end

		return nil
	end

	local function breed_name(unit)
		local unit_data = ScriptUnit.has_extension(unit, "unit_data_system")
		local breed = unit_data and unit_data:breed()

		return breed and breed.name or false
	end

	-- A column of n values, so that writing [1..n] in a frame grows no table.
	local function column(n, value)
		local c = {}

		for i = 1, n do
			c[i] = value
		end

		return c
	end

	-- Whether a watched indicator's display mode changed since its section started (its rows then mix
	-- two configurations).
	local function timer_settings_changed(tr)
		local header = tr.header
		local ids = {}

		for e = 1, #header.entries do
			ids[e] = header.entries[e].id
		end

		local ok, entries = pcall(timer_entries, status_engine(), ids)

		if not ok then
			return true
		end

		for e = 1, #entries do
			if entries[e].mode ~= header.entries[e].mode then
				return true
			end
		end

		return false
	end

	-- What timer_rec answers: the section's counts, why it stopped, and per watch and indicator the
	-- frames in Time (s) with a text and those with "0", "" or "?" (see timer_frame).
	local function timer_summary()
		local tr = B.timer
		local header = tr.header

		if not header then
			return { section = tr.section, on = false }
		end

		local watches = {}

		for w = 1, tr.n_watch do
			local entries = {}

			for e = 1, tr.n_entries do
				local q = (w - 1) * tr.n_entries + e

				entries[e] = { id = header.entries[e].id, time_mode = header.entries[e].time_mode, frames = tr.s_frames[q],
					zero = tr.s_zero[q], empty = tr.s_empty[q], unknown = tr.s_unknown[q] }
			end

			local watch = header.watch[w]

			watches[w] = { unit = watch.unit, bar = watch.bar or nil, breed = watch.breed, entries = entries }
		end

		return {
			section = tr.section,
			on = tr.on,
			frames = tr.n_frames,
			polls = tr.n_polls,
			rows = tr.n_rows,
			texts = tr.n_texts,
			transitions = tr.n_trans,
			stop_reason = tr.stop_reason or nil,
			full = tr.full or nil,
			settings_changed = not tr.on and timer_settings_changed(tr) or nil,
			peer = B.peer,
			watch = watches,
		}
	end

	-- timer_rec: { start = true, units = { i, ... }, boss = bar, entries = { id, ... }, frames = n }
	-- starts a section that watches harness enemies by their index and the target of a boss bar (a
	-- harness enemy too), each made unkillable first as the dots loads' are (a Poxwalker under Bleed 16
	-- or Burn 31 would die before its drain is recorded; status_ending leaves them unkillable while a
	-- section records), and the timed indicators (default: every one). Its columns hold `frames` frames
	-- (12,000 by default, about 75 s at 160 fps) and, unless given, enough polls, rows and texts for
	-- them at 60 fps or more. { stop = true } stops it; without either it answers the summary. One
	-- section at a time; a new one forgets the last one's rows.
	local function timer_rec(cmd)
		local tr = B.timer

		if cmd.stop then
			if tr.on then
				timer_stop(tr, "stop")
			end

			unwatch_notes()

			return timer_summary()
		elseif not cmd.start then
			return timer_summary()
		end

		if tr.on then
			return { error = "timer_rec: a section is recording: stop it first ({ op = \"timer_rec\", stop = true })" }
		end

		local refusal = host_refusal("timer_rec")

		if refusal then
			return { error = refusal }
		end

		local runtime = path_r_runtime()
		local swap = runtime and find_swap(runtime, "draw")

		if not (swap and swap.version == SWAP_VERSION) then
			return { error = "timer_rec: the rows come from this harness's Path R draw swap: install first (after remove, " ..
				"if an older harness installed it)" }
		end

		local engine, rules = engine_and_renewals()

		if not (engine and type(engine.REGISTRY) == "table") then
			return { error = "timer_rec: no status engine with a registry" }
		end

		local watch, units = {}, cmd.units or {}

		for k = 1, #units do
			local unit = B.units[units[k]]

			if not (unit and is_live_minion(unit)) then
				return { error = "timer_rec: no live harness enemy " .. tostring(units[k]) }
			end

			watch[#watch + 1] = { unit = unit, bar = false, index = units[k] }
		end

		if cmd.boss then
			local boss = own_boss_element()
			local targets = boss and rawget(boss, "_active_targets_array")
			local target = targets and targets[cmd.boss]
			local index = target and harness_index(target.unit)

			if not (index and is_live_minion(target.unit)) then
				return { error = "timer_rec: boss bar " .. tostring(cmd.boss) .. " shows no live harness enemy (spawn, then " ..
					"show_boss_bars)" }
			end

			watch[#watch + 1] = { unit = target.unit, bar = cmd.boss, index = index }
		end

		local n_watch = #watch

		if n_watch == 0 then
			return { error = "timer_rec: nothing to watch: units = { 1, ... }, boss = 1" }
		end

		for w = 1, n_watch do
			if not can_be_unkillable(watch[w].unit) then
				return { error = "timer_rec: an enemy's health extension can't be made unkillable" }
			end
		end

		local ok, entries, sources = pcall(timer_entries, engine, cmd.entries)

		if not ok then
			return { error = "timer_rec: " .. tostring(entries) }
		end

		local unwatched = rules and watch_notes(rules)

		if unwatched then
			return { error = "timer_rec: " .. unwatched }
		end

		local n_entries, n_src = #entries, #sources
		local cap_frames = math.max(100, math.min(math.floor(tonumber(cmd.frames) or 12000), 100000))
		local cap_polls = math.floor(tonumber(cmd.polls) or n_watch * (math.ceil(cap_frames / 6) + 1))
		local cap_rows = math.floor(tonumber(cmd.rows) or cap_polls * 6)
		local cap_texts = math.floor(tonumber(cmd.texts) or cap_polls * 2 + n_watch * n_entries)
		local cap_trans = math.floor(tonumber(cmd.transitions) or 4096)
		local header_watch, entry_index, time_mode, src_name, src_slot, ids = {}, {}, {}, {}, {}, {}
		local sl, n_slots = B.status_load, rules and rules.SLOTS or 0

		for w = 1, n_watch do
			local entry = watch[w]

			entry.st, entry.polls = false, -1
			entry.present, entry.text = column(n_src, false), column(n_entries, false)
			entry.hits, entry.seen, entry.fresh = entry.bar and column(n_slots, false), column(n_slots, false), true
			entry.breed = breed_name(entry.unit)
			header_watch[w] = { unit = entry.index, bar = entry.bar, breed = entry.breed }
			make_unkillable(sl, entry.unit)
		end

		for e = 1, n_entries do
			entry_index[e], time_mode[e] = entries[e].index, entries[e].time_mode
			ids[e] = { id = entries[e].id, time_mode = entries[e].time_mode }
		end

		for s = 1, n_src do
			src_name[s] = sources[s].name
			src_slot[s] = rules and rules.SLOT[src_name[s]] or false
		end

		local n_q = n_watch * n_entries
		local section = tr.section + 1

		tr = {
			on = true,
			section = section,
			watch = watch,
			n_watch = n_watch,
			has_boss = cmd.boss ~= nil,
			n_entries = n_entries,
			entry_index = entry_index,
			time_mode = time_mode,
			n_src = n_src,
			src_name = src_name,
			src_slot = src_slot,
			n_slots = n_slots,
			last_t = false,
			stop_reason = false,
			stopped_t = false,
			full = false,
			cap_frames = cap_frames,
			n_frames = 0,
			f_t = column(cap_frames, 0),
			f_dt = column(cap_frames, 0),
			cap_texts = cap_texts,
			n_texts = 0,
			x_frame = column(cap_texts, 0),
			x_w = column(cap_texts, 0),
			x_e = column(cap_texts, 0),
			x_text = column(cap_texts, false),
			cap_polls = cap_polls,
			n_polls = 0,
			p_frame = column(cap_polls, 0),
			p_w = column(cap_polls, 0),
			p_peer = column(cap_polls, false),
			p_fresh = column(cap_polls, false),
			p_row = column(cap_polls, 0),
			p_rows = column(cap_polls, 0),
			pe_on = column(cap_polls * n_entries, false),
			pe_time = column(cap_polls * n_entries, false),
			cap_rows = cap_rows,
			n_rows = 0,
			r_src = column(cap_rows, 0),
			r_stacks = column(cap_rows, 0),
			r_progress = column(cap_rows, 0),
			r_duration = column(cap_rows, 0),
			r_start = column(cap_rows, 0),
			r_next = column(cap_rows, 0),
			r_finished = column(cap_rows, false),
			r_paused = column(cap_rows, false),
			r_hit = column(cap_rows, false),
			r_wait = column(cap_rows, false),
			cap_trans = cap_trans,
			n_trans = 0,
			c_frame = column(cap_trans, 0),
			c_w = column(cap_trans, 0),
			c_s = column(cap_trans, 0),
			c_present = column(cap_trans, false),
			s_frames = column(n_q, 0),
			s_zero = column(n_q, 0),
			s_empty = column(n_q, 0),
			s_unknown = column(n_q, 0),
			header = {
				harness = "timer_rec",
				part = "header",
				version = 1,
				section = section,
				watch = header_watch,
				entries = entries,
				sources = sources,
				poll_interval = engine.POLL_INTERVAL or 0.1,
				peer = B.peer or false,
				started_t = gameplay_clock() or false,
				caps = { frames = cap_frames, polls = cap_polls, rows = cap_rows, texts = cap_texts, transitions = cap_trans },
			},
		}
		B.timer = tr

		return { started = section, watch = header_watch, entries = ids, caps = tr.header.caps }
	end

	-- A Lua constructor for `value` (numbers with every digit, %.17g), into `out`'s pieces: what
	-- timer_dump hands timer_check.lua, which loads it.
	local function lua_literal(value, out)
		local kind = type(value)

		if kind == "number" then
			if value ~= value then
				out[#out + 1] = "(0/0)"
			elseif value == math.huge or value == -math.huge then
				out[#out + 1] = value > 0 and "math.huge" or "-math.huge"
			else
				out[#out + 1] = string.format("%.17g", value)
			end
		elseif kind == "string" then
			out[#out + 1] = string.format("%q", value)
		elseif kind == "boolean" or kind == "nil" then
			out[#out + 1] = tostring(value)
		elseif kind == "table" then
			local n, keys = #value, {}

			out[#out + 1] = "{"

			for i = 1, n do
				lua_literal(value[i], out)
				out[#out + 1] = ","
			end

			for key in pairs(value) do
				if type(key) ~= "number" or key < 1 or key > n or key % 1 ~= 0 then
					keys[#keys + 1] = key
				end
			end

			table.sort(keys, function(a, b)
				return tostring(a) < tostring(b)
			end)

			for i = 1, #keys do
				out[#out + 1] = "["
				lua_literal(keys[i], out)
				out[#out + 1] = "]="
				lua_literal(value[keys[i]], out)
				out[#out + 1] = ","
			end

			out[#out + 1] = "}"
		else
			error("timer_dump: no constructor for a " .. kind)
		end
	end

	-- { lua = "return <constructor>" } and the rest of `reply`.
	local function lua_reply(value, reply)
		local out = { "return " }

		lua_literal(value, out)
		reply.lua = table.concat(out)

		return reply
	end

	local CENSUS_PART, RENEWALS_PART = "census", "renewals"

	-- census's dump: its templates, enemies, longest frame and events `from` to `from + count - 1`.
	local function census_dump(cmd)
		local census = B.census

		if not census.header then
			return { error = "timer_dump: no census yet" }
		end

		if census.on then
			return { error = "timer_dump: the census is counting: stop it first ({ op = \"census\", on = false })" }
		end

		local from = math.max(1, math.floor(tonumber(cmd.from) or 1))
		local to = math.min(census.n_events, from + math.max(1, math.floor(tonumber(cmd.count) or 5000)) - 1)
		local events = {}

		for c = from, to do
			events[#events + 1] = { census.e_t[c], census.e_start[c], census.e_unit[c], census.e_s[c], census.e_kind[c],
				census.e_stacks[c], census.e_value[c] }
		end

		local header = census.header
		local chunk = { harness = "census", part = CENSUS_PART, entries = header.entries, sources = header.sources,
			units = header.units, poll_interval = header.poll_interval, longest_dt = census.longest_dt, full = census.full,
			n_events = census.n_events, from = from, to = to, events = events }

		return lua_reply(chunk, { part = CENSUS_PART, from = from, to = to, more = to < census.n_events })
	end

	-- renewals' dump: its sources, enemies, end and rows `from` to `from + count - 1`.
	local function renewals_dump(cmd)
		local rn = B.renewals
		local header = rn.header

		if not header then
			return { error = "timer_dump: no renewals log yet" }
		end

		if rn.on then
			return { error = "timer_dump: renewals is on: stop it first ({ op = \"renewals\", on = false })" }
		end

		local from = math.max(1, math.floor(tonumber(cmd.from) or 1))
		local to = math.min(rn.n_rows, from + math.max(1, math.floor(tonumber(cmd.count) or 5000)) - 1)
		local rows = {}

		for r = from, to do
			rows[#rows + 1] = { rn.r_t[r], rn.r_unit[r], rn.r_s[r], rn.r_stacks[r], rn.r_start[r], rn.r_hit[r],
				rn.r_counted[r] }
		end

		local chunk = { harness = "renewals", part = RENEWALS_PART, sources = header.sources, units = header.units,
			ended_t = rn.ended_t, stop_reason = rn.stop_reason, n_rows = rn.n_rows, lost = rn.lost, from = from, to = to,
			rows = rows }

		return lua_reply(chunk, { part = RENEWALS_PART, from = from, to = to, more = to < rn.n_rows })
	end

	-- timer_dump: { part = "header" } the section's header; { from = k, count = n } (2,000 by default)
	-- the rows of frames k to k + n - 1 (their texts, polls and transitions); { part = "census", from,
	-- count } the census's, { part = "renewals", from, count } renewals'. Each reply's `lua` is a chunk
	-- returning a table, for timer_check.lua. Only while nothing records.
	local function timer_dump(cmd)
		local part = cmd.part or "rows"

		if part == CENSUS_PART then
			return census_dump(cmd)
		elseif part == RENEWALS_PART then
			return renewals_dump(cmd)
		end

		local tr = B.timer
		local header = tr.header

		if not header then
			return { error = "timer_dump: no section recorded" }
		end

		if tr.on then
			return { error = "timer_dump: the section is recording: stop it first ({ op = \"timer_rec\", stop = true })" }
		end

		if part == "header" then
			header.frames, header.polls, header.rows, header.texts = tr.n_frames, tr.n_polls, tr.n_rows, tr.n_texts
			header.transitions, header.stop_reason, header.stopped_t = tr.n_trans, tr.stop_reason, tr.stopped_t
			header.full, header.settings_changed = tr.full, timer_settings_changed(tr)

			return lua_reply(header, { part = "header", section = tr.section })
		elseif part ~= "rows" then
			return { error = "timer_dump: part \"header\", \"rows\", \"census\" or \"renewals\"" }
		end

		local from = math.max(1, math.floor(tonumber(cmd.from) or 1))
		local to = math.min(tr.n_frames, from + math.max(1, math.floor(tonumber(cmd.count) or 2000)) - 1)
		local t, dt, texts, polls, transitions = {}, {}, {}, {}, {}
		local n_entries = tr.n_entries

		for k = from, to do
			t[#t + 1], dt[#dt + 1] = tr.f_t[k], tr.f_dt[k]
		end

		for c = 1, tr.n_texts do
			local k = tr.x_frame[c]

			if k >= from and k <= to then
				texts[#texts + 1] = { k, tr.x_w[c], tr.x_e[c], tr.x_text[c] }
			end
		end

		for p = 1, tr.n_polls do
			local k = tr.p_frame[p]

			if k >= from and k <= to then
				local on, time, rows = {}, {}, {}
				local base = (p - 1) * n_entries

				for e = 1, n_entries do
					on[e], time[e] = tr.pe_on[base + e], tr.pe_time[base + e]
				end

				for r = tr.p_row[p], tr.p_row[p] + tr.p_rows[p] - 1 do
					rows[#rows + 1] = { tr.r_src[r], tr.r_stacks[r], tr.r_progress[r], tr.r_duration[r], tr.r_start[r],
						tr.r_next[r], tr.r_finished[r], tr.r_paused[r], tr.r_hit[r], tr.r_wait[r] }
				end

				polls[#polls + 1] = { frame = k, w = tr.p_w[p], peer = tr.p_peer[p], fresh = tr.p_fresh[p], on = on,
					time = time, rows = rows }
			end
		end

		for c = 1, tr.n_trans do
			local k = tr.c_frame[c]

			if k >= from and k <= to then
				transitions[#transitions + 1] = { k, tr.c_w[c], tr.c_s[c], tr.c_present[c] }
			end
		end

		local chunk = { harness = "timer_rec", part = "rows", section = tr.section, from = from, to = to, t = t, dt = dt,
			texts = texts, polls = polls, transitions = transitions }

		return lua_reply(chunk, { part = "rows", section = tr.section, from = from, to = to, more = to < tr.n_frames })
	end

	-- hold: { unit = i, name = template, count = n, seconds = s, period = 0.3, owner = j } keeps
	-- template `name` on harness enemy i at n stacks (see hold_visit) for s seconds, or until stopped;
	-- owner j, another harness enemy, as its owner unit. { unit, name, add = n } adds n stacks once;
	-- { unit, name, add_duration = s } calls add_duration_of_stacking_buff once. A new hold of the same
	-- enemy and template replaces the old one. { stop = true } releases every hold, or those of `unit`
	-- and `name` when given. The work runs in the next frames (see the frame's section).
	local function hold(cmd)
		if cmd.stop then
			local released, i = 0, 1

			while i <= B.n_holds do
				local entry = B.holds[i]

				if (cmd.unit == nil or entry.index == cmd.unit) and (cmd.name == nil or entry.name == cmd.name) then
					B.n_holds = drop_at(B.holds, i, B.n_holds)
					released = released + 1
				else
					i = i + 1
				end
			end

			return { released = released, holds = B.n_holds }
		end

		local refusal = host_refusal("hold")

		if refusal then
			return { error = refusal }
		end

		local unit, name = B.units[cmd.unit], cmd.name

		if not (unit and is_live_minion(unit) and ScriptUnit.has_extension(unit, "buff_system")) then
			return { error = "hold: no live harness enemy " .. tostring(cmd.unit) .. " with a buff extension" }
		end

		local template = type(name) == "string" and require("scripts/settings/buff/buff_templates")[name]

		if not template then
			return { error = "hold: no buff template " .. tostring(name) }
		elseif not template.max_stacks then
			return { error = "hold: " .. name .. " does not stack, so it can't be refreshed" }
		elseif IS_DOT_TEMPLATE[name] and not can_be_unkillable(unit) then
			return { error = "hold: the enemy can't be made unkillable for a DoT" }
		end

		local kind, count = "hold", math.floor(tonumber(cmd.count) or 0)

		if cmd.add then
			kind, count = "add", math.floor(tonumber(cmd.add) or 0)
		elseif cmd.add_duration then
			kind, count = "add_duration", 0

			if type(cmd.add_duration) ~= "number" then
				return { error = "hold: add_duration is a number of seconds" }
			end
		end

		if kind ~= "add_duration" and (count < 1 or count > template.max_stacks) then
			return { error = "hold: a count from 1 to " .. name .. "'s " .. template.max_stacks .. " stacks" }
		end

		local owner = false

		if cmd.owner then
			owner = B.units[cmd.owner]

			if not (owner and owner ~= unit and is_live_minion(owner)) then
				return { error = "hold: the owner must be another live harness enemy" }
			end
		end

		local now = gameplay_clock()
		local seconds = tonumber(cmd.seconds)
		local entry = {
			index = cmd.unit,
			unit = unit,
			name = name,
			kind = kind,
			count = count,
			amount = cmd.add_duration or 0,
			period = math.max(tonumber(cmd.period) or 0.3, 0.05),
			next_t = now,
			until_t = seconds and now + seconds or false,
			owner = owner,
			fixed_time = require("scripts/utilities/fixed_frame").get_latest_fixed_time,
			adds = 0,
			refreshes = 0,
			done = 0,
		}

		if kind == "hold" then
			for i = 1, B.n_holds do
				local other = B.holds[i]

				if other.kind == "hold" and other.unit == unit and other.name == name then
					B.holds[i] = entry

					return { hold = name, unit = cmd.unit, count = count, replaced = true, holds = B.n_holds }
				end
			end
		end

		B.n_holds = B.n_holds + 1
		B.holds[B.n_holds] = entry

		return { [kind] = name, unit = cmd.unit, count = count, seconds = seconds, holds = B.n_holds }
	end

	-- pause_kw: { unit = i, keyword = name, seconds = s } holds the infinite-duration keyword on harness
	-- enemy i for s seconds (3 by default; see pause_tick). { stop = true } ends every pause.
	local function pause_kw(cmd)
		if cmd.stop then
			local ended = B.n_pauses

			B.pauses, B.n_pauses = {}, 0

			return { ended = ended }
		end

		local refusal = host_refusal("pause_kw")

		if refusal then
			return { error = refusal }
		end

		local unit = B.units[cmd.unit]
		local buff_extension = unit and is_live_minion(unit) and ScriptUnit.has_extension(unit, "buff_system")

		if not (buff_extension and type(rawget(buff_extension, "_keywords")) == "table") then
			return { error = "pause_kw: no live harness enemy " .. tostring(cmd.unit) .. " with a buff extension's keywords" }
		end

		local keywords = require("scripts/settings/buff/buff_settings").keywords

		-- BuffSettings.keywords is an enum that raises for a name it lacks (table.enum), so rawget.
		if type(cmd.keyword) ~= "string" or rawget(keywords, cmd.keyword) == nil then
			return { error = "pause_kw: no keyword " .. tostring(cmd.keyword) .. " (infinite_holy_debuff, " ..
				"infinite_flamer_assault_debuff)" }
		end

		local seconds = tonumber(cmd.seconds) or 3

		B.n_pauses = B.n_pauses + 1
		B.pauses[B.n_pauses] = { index = cmd.unit, unit = unit, keyword = cmd.keyword, until_t = gameplay_clock() + seconds,
			frames = 0 }

		return { keyword = cmd.keyword, unit = cmd.unit, seconds = seconds, pauses = B.n_pauses }
	end

	-- peer: { peer = "client" } or "host" has the status engine follow that peer's rules for Time (s)
	-- (Status.set_peer, increment 14's D10: a module function, never saved, a reload resets it), through
	-- the engine the core hands out (HealthbarsCore.lua's get_status, through Path R's runtime);
	-- without `peer`, each buff extension's own again (_is_server). remove resets it.
	local function peer(cmd)
		local engine = status_engine()

		if not (engine and type(engine.set_peer) == "function") then
			return { error = "peer: this Healthbars has no Status.set_peer" }
		end

		local name = cmd.peer

		if name ~= nil and name ~= "host" and name ~= "client" then
			return { error = "peer: \"host\", \"client\", or none for the buff extensions' own" }
		end

		engine.set_peer(name)
		B.peer = name

		return { peer = name or "the buff extensions' own" }
	end

	-- The time texts glyphs measures (increment 14's D3: whole seconds, "~" an estimate, "?" not known)
	-- and the status texts' font, the nameplates' (HealthbarsDraw.lua's Draw.attach_text;
	-- scripts/managers/ui/ui_font_settings.lua:193-205).
	local GLYPH_TEXTS = { "8", "88", "~8", "~88", "?" }
	local GLYPH_FONT = "proxima_nova_bold"
	local GLYPH_LINE_BOX = 4096

	-- glyphs: { from = 10, to = 24, texts = { ... }, box = 25 } measures each time text at each text size with
	-- UIRenderer.text_size (scripts/managers/ui/ui_renderer.lua:1118-1150) as Path R draws a DoT's or
	-- debuff's number: the font size times the HUD scale, in the slot's 25 x 25 box at the HUD scale
	-- (`box`: another width, 29 for the wide one a longer text gets since increment 16),
	-- with the status texts' options right and bottom (HealthbarsDraw.lua's grid_slots and
	-- options_for): its width on one line, its height there and in the box, whether that width fits
	-- the box, and whether it wraps (taller in the box than on one line). The line is measured left
	-- and top in a box far wider than any of the texts: right-aligned without a box, text_size's
	-- extents have no width (the timer session's first run gave 0 for every text). Input for #158
	-- (increment 16); it changes nothing. Reads only.
	local function glyphs(cmd)
		local ui_manager = Managers.ui
		local hud = ui_manager and ui_manager:get_hud()
		local ui_renderer = hud and hud:ui_renderer()

		if not ui_renderer then
			return { error = "glyphs: no HUD renderer" }
		end

		local UIRenderer = require("scripts/managers/ui/ui_renderer")
		local text_style = require(DEFAULT_PASS_STYLES).text
		local scale = require(HUD_UTILITY).hud_scale()
		local box, box_h = (tonumber(cmd.box) or 25) * scale, 25 * scale
		local function options_for(horizontal, vertical)
			return require(UI_FONTS).get_font_options_by_style({
				line_spacing = text_style.line_spacing,
				character_spacing = text_style.character_spacing,
				drop_shadow = text_style.drop_shadow,
				text_horizontal_alignment = horizontal,
				text_vertical_alignment = vertical,
			}, {})
		end

		local options, line_options = options_for("right", "bottom"), options_for("left", "top")
		local line_box = { GLYPH_LINE_BOX, GLYPH_LINE_BOX }
		local texts = cmd.texts or GLYPH_TEXTS
		local rows = {}

		for k = 1, #texts do
			local text = texts[k]

			for size = math.floor(tonumber(cmd.from) or 10), math.floor(tonumber(cmd.to) or 24) do
				local font_size = math.max(size * scale, 1)
				-- In the box only its height counts: a text wider than the box wraps inside it.
				local ok, boxed, height = pcall(UIRenderer.text_size, ui_renderer, text, GLYPH_FONT, font_size, { box, box_h },
					options)
				local line_ok, width, line_height = pcall(UIRenderer.text_size, ui_renderer, text, GLYPH_FONT, font_size,
					line_box, line_options)

				if ok and line_ok then
					rows[#rows + 1] = { text = text, size = size, width = width, height = height, line_height = line_height,
						fits = width <= box, wraps = height > line_height * 1.5 }
				else
					rows[#rows + 1] = { text = text, size = size, error = tostring(ok and width or boxed) }
				end
			end
		end

		return { font = GLYPH_FONT, hud_scale = scale, box = box, rows = rows }
	end

	-- census: { on = true, entries = { id, ... }, events = n } counts, on the harness's own enemies, what
	-- the server does with the timed indicators' templates (all, or those of `entries`; see
	-- census_event) and logs up to n events (20,000 by default), through swaps of MinionBuffExtension's
	-- methods; { on = false } stops it and restores them (remove does too); without `on` it answers
	-- the counts so far. As host in the Psykhanium, against harness enemies, with the tester's own
	-- weapons.
	local CENSUS_LABEL = "MinionBuffExtension"

	local function census_answer()
		local census = B.census
		local templates = {}

		for name, counts in pairs(census.counts) do
			local at = {}

			for stacks, n in pairs(counts.at) do
				at[tostring(stacks)] = n
			end

			templates[name] = { rpc_adds = counts.rpc_adds, rpc_removes = counts.rpc_removes,
				cap_refreshes = counts.cap_refreshes, applier_refreshes = counts.applier_refreshes,
				add_durations = counts.add_durations, refreshed_at = at }
		end

		return { on = census.on, events = census.n_events, full = census.full or nil, longest_dt = census.longest_dt,
			error = census.error or nil, templates = templates }
	end

	-- A census swap's call of census_event, protected: the swaps run inside the game's buff code.
	local function census_call(buff_extension, name, kind, value, start)
		local ok, err = pcall(B.impl.census_event, buff_extension, name, kind, value, start)

		if not ok then
			B.census.error = tostring(err)
		end
	end

	local function census(cmd)
		local state = B.census

		if cmd.on == false then
			local report = {}

			state.on = false
			restore_swaps(CENSUS_LABEL, report)

			local answer = census_answer()

			answer.swaps = report

			return answer
		elseif cmd.on ~= true then
			return census_answer()
		end

		if state.on then
			return { error = "census: on already" }
		end

		local refusal = host_refusal("census")

		if refusal then
			return { error = refusal }
		end

		local MBE = CLASS.MinionBuffExtension

		if type(MBE) ~= "table" then
			return { error = "census: no MinionBuffExtension class" }
		end

		local ok, entries, sources, source_of = pcall(timer_entries, status_engine(), cmd.entries)

		if not ok then
			return { error = "census: " .. tostring(entries) }
		end

		local counts, unit_index, units = {}, {}, {}

		for name in pairs(source_of) do
			counts[name] = { rpc_adds = 0, rpc_removes = 0, cap_refreshes = 0, applier_refreshes = 0, add_durations = 0, at = {} }
		end

		for i = 1, #B.units do
			local unit = B.units[i]

			if is_live_minion(unit) then
				unit_index[unit] = i
				units[i] = breed_name(unit)
			end
		end

		local cap = math.floor(tonumber(cmd.events) or 20000)
		local engine = status_engine()

		state = {
			on = true,
			tracked = source_of,
			unit_index = unit_index,
			counts = counts,
			cap_events = cap,
			n_events = 0,
			e_t = column(cap, 0),
			e_start = column(cap, false),
			e_unit = column(cap, 0),
			e_s = column(cap, 0),
			e_kind = column(cap, 0),
			e_stacks = column(cap, 0),
			e_value = column(cap, false),
			longest_dt = 0,
			last_t = false,
			full = false,
			error = false,
			header = { entries = entries, sources = sources, units = units, poll_interval = engine.POLL_INTERVAL or 0.1 },
		}
		B.census = state

		local report = {}

		report[#report + 1] = install_swap(MBE, CENSUS_LABEL, "_check_max_stacks_cap", function(original)
			return function(self, template, t)
				local can_add = original(self, template, t)

				if can_add == false then
					census_call(self, template.name, 3)
				end

				return can_add
			end
		end)
		report[#report + 1] = install_swap(MBE, CENSUS_LABEL, "refresh_duration_of_stacking_buff", function(original)
			return function(self, buff_name, t)
				original(self, buff_name, t)
				census_call(self, buff_name, 4)
			end
		end)
		report[#report + 1] = install_swap(MBE, CENSUS_LABEL, "add_duration_of_stacking_buff", function(original)
			return function(self, buff_name, amount)
				original(self, buff_name, amount)
				census_call(self, buff_name, 5, amount)
			end
		end)
		report[#report + 1] = install_swap(MBE, CENSUS_LABEL, "_add_rpc_synced_buff", function(original)
			return function(self, template, t, ...)
				local index = original(self, template, t, ...)
				local instance = rawget(self, "_buffs_by_index")[index]

				census_call(self, template.name, 1, instance and rawget(instance, "_duration_bonus_multiplier") or 1, t)

				return index
			end
		end)
		report[#report + 1] = install_swap(MBE, CENSUS_LABEL, "_remove_rpc_synced_buff", function(original)
			return function(self, index)
				local instance = rawget(self, "_buffs_by_index")[index]
				local name = instance and instance:template_name()

				original(self, index)

				if name then
					census_call(self, name, 2)
				end
			end
		end)

		local live = 0

		for _ in pairs(units) do
			live = live + 1
		end

		return { census = "on", swaps = report, templates = #sources, units = live }
	end

	-- A line per player unit alive, on any peer: whose it is, without a name, the slot in hand, how many
	-- traits its item has and which sources Healthbars finds in them, each with the stacks at which the
	-- blessing renews it. HealthbarsRenewals.lua logs nothing of an item without traits, as the game's own
	-- bots have none, so this shows whether a teammate's blessings can be read. It looks where a hit does
	-- (blessed) and reads the item with Healthbars' own read_item. (No local of the block, which is at Lua's
	-- 200.)
	function timer_commands.player_items()
		local _, rules = engine_and_renewals()

		if not rules then
			return nil
		end

		-- The value of the local `name` that the function `fn` uses, or nil.
		local function upvalue(fn, name)
			for i = 1, type(fn) == "function" and debug.getupvalue and debug.getinfo(fn, "u").nups or 0 do
				local key, value = debug.getupvalue(fn, i)

				if key == name then
					return value
				end
			end

			return nil
		end

		local blessed = (find_swap(rules, "note") or {}).original or rules.note

		for _, name in ipairs({ "apply", "attacker_fits", "asked", "blessed" }) do
			blessed = upvalue(blessed, name)
		end

		local items, read_item = upvalue(blessed, "ITEMS"), upvalue(blessed, "read_item")
		local own, lines = Managers.player:local_player(1), {}

		for _, player in pairs(Managers.player:players()) do
			local unit = player.player_unit

			if unit and HEALTH_ALIVE[unit] then
				local unit_data = ScriptUnit.has_extension(unit, "unit_data_system")
				local loadout = ScriptUnit.has_extension(unit, "visual_loadout_system")
				local slot_name = unit_data and unit_data:read_component("inventory").wielded_slot
				local item = loadout and slot_name and loadout:item_from_slot(slot_name)
				local whose = player == own and "own" or player:is_human_controlled() and "teammate" or "bot"
				local line = whose .. ", " .. (slot_name or "no slot") .. ": "

				if not item then
					line = line .. "no item"
				elseif not (items and read_item) then
					line = line .. #(item.traits or {}) .. " traits, but Healthbars' reading was not found"
				else
					local blessings, found = items[item], {}

					if not blessings then
						blessings = read_item(item)
						-- Healthbars reads it again itself when a hit asks for it.
						items[item] = nil
					end

					for slot = 1, rules.SLOTS do
						if blessings[slot] then
							found[#found + 1] = rules.SOURCES[slot][1] .. " at " .. blessings[slot].n
						end
					end

					found = found[1] and table.concat(found, ", ") or "no source"
					line = line .. #(item.traits or {}) .. " traits, " .. found
				end

				lines[#lines + 1] = line
			end
		end

		table.sort(lines)

		return lines
	end

	-- renewals: { on = true, rows = n } logs, on the harness's own enemies alive now, the renewals of every
	-- source with a slot in Healthbars' hits and the hits it noted (see renewals_rows), up to n rows
	-- (20,000 by default); { on = false } stops it (remove does too); without `on` it answers a smoke view: per
	-- source the renewals without a stack gained and the hits so far, and the players' items in hand
	-- (player_items), these on a client too. The log only as host in the Psykhanium, with { op = "peer", peer =
	-- "client" } and an indicator of such a source in Time (s), as Healthbars notes no hit otherwise, and with
	-- the tester's own weapons: a hold renews without a hit, and a paused buff's start moves every frame.
	local function renewals_answer()
		local rn, templates = B.renewals, {}

		for s = 1, rn.header and rn.n_src or 0 do
			templates[rn.src_name[s]] = { silent_renewals = rn.n_silent[s], hits = rn.n_hits[s] }
		end

		-- An error of the players' items must not cost the log its answer.
		local ok, players = pcall(timer_commands.player_items)

		return { on = rn.on, rows = rn.n_rows, lost = rn.lost, stop_reason = rn.stop_reason or nil, templates = templates,
			players = ok and players or not ok and "error: " .. tostring(players) or nil }
	end

	local function renewals(cmd)
		local rn = B.renewals

		if cmd.on == false then
			if rn.on then
				renewals_stop(rn, "off")
			end

			unwatch_notes()

			return renewals_answer()
		elseif cmd.on ~= true then
			return renewals_answer()
		end

		if rn.on then
			return { error = "renewals: on already" }
		end

		local refusal = host_refusal("renewals")

		if refusal then
			return { error = refusal }
		end

		local runtime = path_r_runtime()
		local swap = runtime and find_swap(runtime, "draw")

		if not (swap and swap.version == SWAP_VERSION) then
			return { error = "renewals: the rows come from this harness's Path R draw swap: install first (after remove, " ..
				"if an older harness installed it)" }
		end

		local engine, rules = engine_and_renewals()

		if not (rules and type(engine.report_time) == "function") then
			return { error = "renewals: this Healthbars counts no Time (s) from hits" }
		elseif not engine.report_time(true) then
			return { error = "renewals: Healthbars notes no hit now: { op = \"peer\", peer = \"client\" } first, and an " ..
				"indicator with hits (Phosphor Burn) in Time (s)" }
		end

		local unwatched = watch_notes(rules)

		if unwatched then
			return { error = "renewals: " .. unwatched }
		end

		local templates = require("scripts/settings/buff/buff_templates")
		local sources, src_name, n_src = {}, {}, rules.SLOTS

		for name, slot in pairs(rules.SLOT) do
			sources[slot], src_name[slot] = timer_template(name, templates[name]), name
		end

		local units, index, breeds = {}, {}, {}

		for i = 1, #B.units do
			local unit = B.units[i]

			if is_live_minion(unit) then
				units[#units + 1], index[#index + 1] = unit, i
				breeds[i] = breed_name(unit)
			end
		end

		local n_units = #units

		local cap = math.max(1, math.floor(tonumber(cmd.rows) or 20000))
		local n_q = n_units * n_src

		B.renewals = {
			on = true,
			report_time = engine.report_time,
			boss_states = rules.BOSS_STATES,
			units = units,
			index = index,
			n_units = n_units,
			followed = column(n_units, false),
			n_src = n_src,
			src_name = src_name,
			last_stacks = column(n_q, 0),
			last_start = column(n_q, false),
			last_hit = column(n_q, false),
			last_counted = column(n_q, false),
			last_polls = column(n_units, 0),
			n_silent = column(n_src, 0),
			n_hits = column(n_src, 0),
			cap_rows = cap,
			n_rows = 0,
			lost = 0,
			full_t = false,
			last_t = false,
			ended_t = false,
			stop_reason = false,
			r_t = column(cap, 0),
			r_unit = column(cap, 0),
			r_s = column(cap, 0),
			r_stacks = column(cap, 0),
			r_start = column(cap, false),
			r_hit = column(cap, false),
			r_counted = column(cap, false),
			header = { sources = sources, units = breeds },
		}

		return { renewals = "on", sources = src_name, units = n_units, rows = cap }
	end

	-- What status shows of the timer session.
	local function timer_status()
		local tr, state = B.timer, B.census

		return {
			section = tr.section,
			on = tr.on,
			frames = tr.n_frames,
			stop_reason = tr.stop_reason or nil,
			holds = B.n_holds,
			hold_error = B.hold_error,
			pauses = B.n_pauses,
			peer = B.peer,
			census = state.on,
			census_events = state.n_events,
			renewals = B.renewals.on,
			renewals_rows = B.renewals.n_rows,
		}
	end

	timer_commands.timer_rec = timer_rec
	timer_commands.timer_dump = timer_dump
	timer_commands.hold = hold
	timer_commands.pause_kw = pause_kw
	timer_commands.peer = peer
	timer_commands.glyphs = glyphs
	timer_commands.census = census
	timer_commands.renewals = renewals
	timer_commands.timer_status = timer_status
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
		healthbars_renderer = healthbars_renderer(get_mod("Healthbars")),
		path_r = path_r_runtime() ~= nil,
		uithrottle_loaded = throttle ~= nil,
		uithrottle_enabled = throttle ~= nil and throttle:is_enabled(),
		markers_by_type = by_type,
	}
end

-- The status engine's poll schedule and counters, or nil (see status_engine).
local function status_info()
	local engine = status_engine()

	if not engine then
		return nil
	end

	local counters = {}

	snapshot_status(counters)

	return {
		schedule = type(engine.get_schedule) == "function" and engine.get_schedule() or nil,
		counters = counters,
	}
end

-- The numbers condition: on or not, its targets and interval while on, its counters, why it
-- stopped, and the harness's live enemies: how many, the first one's maximum health and the lowest
-- health share among them (below NUMBERS_FLOOR plus a hit, an enemy is skipped).
local function numbers_status()
	local nb = B.numbers
	local live, max_health, lowest = 0, nil, nil

	for i = 1, #B.units do
		local unit = B.units[i]
		local health = HEALTH_ALIVE[unit] and ScriptUnit.has_extension(unit, "health_system")

		if health then
			local share = health:current_health() / health:max_health()

			live = live + 1
			max_health = max_health or health:max_health()
			lowest = lowest and math.min(lowest, share) or share
		end
	end

	local info = {
		on = nb.on,
		targets = nb.on and nb.n_targets or nil,
		interval_s = nb.on and nb.interval or nil,
		max_hit = nb.max_hit,
		stopped = nb.stopped or nil,
		live_units = live,
		max_health = max_health,
		lowest_health_share = lowest,
	}

	snapshot_numbers(info)

	return info
end

-- The status condition: on or not, its load, targets and period while on, its counters, why it
-- stopped, the enemies the dots load left unkillable, and the seconds since a visit last saw an
-- enemy's health change (dots: a warm-up is done once that passes 2).
local function status_load_status()
	local sl = B.status_load
	local info = {
		on = sl.on,
		load = sl.on and sl.load or nil,
		targets = sl.on and sl.n_targets or nil,
		period_s = sl.on and sl.spec.period or nil,
		unkillable = sl.n_unkillable,
		stopped = sl.stopped or nil,
		health_quiet_s = sl.health_changed_t and B.last_frame_t and B.last_frame_t - sl.health_changed_t or nil,
	}

	snapshot_status_load(info)

	return info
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
	local healthbars = get_mod("Healthbars")
	local runtime = path_r_runtime()
	local path_r

	if runtime then
		local element = runtime.attached
		local dev = runtime.dev or {}

		path_r = {
			knobs = {
				force_visible = dev.force_visible == true,
				sleep = dev.sleep == true,
				los_assume_clear = dev.los_assume_clear == true,
				los_clear = dev.los_clear == true,
				frustum_check = dev.frustum_check == true,
			},
			-- What UIThrottle made of the element: "exempt" for an element with
			-- _ui_throttle_exempt (UIThrottle.lua:569-605). Nil without UIThrottle.
			ui_throttle_mode = element and rawget(element, "_ui_throttle_mode") or nil,
			ui_throttle_reason = element and rawget(element, "_ui_throttle_reason") or nil,
			counters = type(runtime.dev_snapshot) == "function" and runtime.dev_snapshot({}) or nil,
		}
	end

	return {
		swaps = swaps,
		renderer = healthbars_renderer(healthbars),
		healthbar_markers = { alive = alive, drawn = drawn, visible = visible },
		path_r = path_r,
		status_engine = status_info(),
		numbers = protected(numbers_status),
		status_load = protected(status_load_status),
		boss = {
			force_writes = B.boss_force_writes == true,
			renderer_kept = B.boss_ui_renderer ~= nil,
			writes = (layout_counters() or {}).boss_writes,
			progress_bar_open = B.progress_bar ~= nil and B.progress_bar.objective ~= nil,
		},
		units = #B.units,
		timer = protected(timer_commands.timer_status),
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
-- Conditions: { enabled = false } turns Healthbars off through DMF; renderer = "markers" or "r"
-- switches the renderer through Healthbars' dev_set_renderer (while Healthbars is on; on a
-- Healthbars without the switch "r" holds as it is and "markers" is refused); sleep = true
-- puts every Healthbars marker out of reach (template.max_distance = -1) and has Path R's draw
-- return at once (dev.sleep); visible = true keeps every Healthbars bar visible as if it had just
-- taken damage (Path R: dev.force_visible); los_assume_clear = true starts Path R's new records in
-- clear view (a blocked result still fades them out); los_clear = true counts every line-of-sight
-- result of Path R as clear for the whole block, so every bar in view is drawn; frustum_check = true
-- has Path R's draw also ask Camera.inside_frustum and count where it disagrees with the draw's own
-- test (the counters frustum_checks and frustum_mismatches, split into frustum_draw_only,
-- frustum_engine_only_screen and frustum_engine_only_near); numbers = true hits the harness's own
-- enemies so that each bar keeps about one damage number (numbers_tick; refused outside the
-- Psykhanium as host, or without a live enemy the harness spawned); status = "free2", "free4",
-- "free6", "dots" or "dots7" keeps that load of debuffs or DoTs on the harness's own enemies
-- (status_tick; refused likewise, and in a run that names two loads, or a dots load and a numbers
-- condition, whose hits the DoTs' damage would stop).
local function start(options)
	if #B.swaps == 0 then
		return { error = "install first" }
	end

	if B.run and not B.run.done then
		return { error = "a run is in progress" }
	end

	if not find_swap(CLASS.UIManager, "update") then
		return { error = "UIManager.update is not swapped, so no condition could be applied: run remove, then install" }
	end

	for i = 1, #B.swaps do
		if B.swaps[i].version ~= SWAP_VERSION then
			return { error = "the swaps are an older harness's, whose wrappers run its own code: run remove, then " ..
				"install" }
		end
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
	local load, numbers
	-- A Healthbars without the renderer switch has no world markers to switch to (see
	-- healthbars_renderer).
	local healthbars = get_mod("Healthbars")
	local no_markers = healthbars ~= nil and rawget(healthbars, "_renderer") == nil
		and healthbars_renderer(healthbars) == "r"

	for i = 1, #pattern do
		local name = pattern[i]
		local condition = conditions[name]

		if not condition then
			return { error = "unknown condition " .. tostring(name) }
		end

		local status_load = condition.status

		if status_load ~= nil then
			if not STATUS_LOADS[status_load] then
				return { error = "condition " .. tostring(name) .. ": status must be \"free2\", \"free4\", \"free6\", \"dots\" or " ..
					"\"dots7\"" }
			end

			local refusal = status_refusal()

			if refusal then
				return { error = "condition " .. tostring(name) .. ": " .. refusal }
			end

			if load and load ~= status_load then
				return { error = "status: one load per run, not " .. load .. " and " .. status_load }
			end

			load = status_load
		end

		numbers = numbers or condition.numbers == true

		if load and STATUS_LOADS[load].unkillable and numbers then
			return { error = "status: the " .. load .. " load's damage would stop a numbers condition's hits: not in one run" }
		end

		if condition.renderer ~= nil and condition.renderer ~= "markers" and condition.renderer ~= "r" then
			return { error = "condition " .. tostring(name) .. ": renderer must be \"markers\" or \"r\"" }
		end

		if condition.renderer == "markers" and no_markers then
			return { error = "condition " .. tostring(name) .. ": this Healthbars has no world-marker renderer (no " ..
				"renderer switch), only Path R" }
		end

		if condition.numbers == true then
			local refusal = numbers_refusal()

			if refusal then
				return { error = "condition " .. tostring(name) .. ": " .. refusal }
			end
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

		-- Path R's counters at the block's start and end, given every field now (an empty table
		-- without Path R).
		local r_at_start, r_at_end = {}, {}

		snapshot_path_r(r_at_start)
		snapshot_path_r(r_at_end)

		-- The status engine's counters at the block's start and end, likewise.
		local status_at_start, status_at_end = {}, {}

		snapshot_status(status_at_start)
		snapshot_status(status_at_end)

		-- The boss bar writes at the block's start and end, likewise.
		local boss_at_start, boss_at_end = {}, {}

		snapshot_boss(boss_at_start)
		snapshot_boss(boss_at_end)

		-- The numbers condition's counters at the block's start and end, likewise.
		local numbers_at_start, numbers_at_end = {}, {}

		snapshot_numbers(numbers_at_start)
		snapshot_numbers(numbers_at_end)

		-- The status condition's counters at the block's start and end, likewise.
		local load_at_start, load_at_end = {}, {}

		snapshot_status_load(load_at_start)
		snapshot_status_load(load_at_end)

		plan[i] = {
			label = name,
			enabled = condition.enabled,
			renderer = condition.renderer,
			sleep = condition.sleep,
			visible = condition.visible,
			los_assume_clear = condition.los_assume_clear,
			los_clear = condition.los_clear,
			frustum_check = condition.frustum_check,
			numbers = condition.numbers,
			status = condition.status,
			data = data,
			r_at_start = r_at_start,
			r_at_end = r_at_end,
			status_at_start = status_at_start,
			status_at_end = status_at_end,
			boss_at_start = boss_at_start,
			boss_at_end = boss_at_end,
			numbers_at_start = numbers_at_start,
			numbers_at_end = numbers_at_end,
			load_at_start = load_at_start,
			load_at_end = load_at_end,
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
		stop_numbers_at_despawn()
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
	boss_dump = boss_dump,
	boss_names = boss_names,
	boss_grudge = function()
		return boss_grudge(cmd.bar, cmd.count)
	end,
	-- { open = true, progress = 0.5 } shows the large objective progress bar with a stand-in
	-- objective; { open = false } closes it (see progress_bar). remove closes it too.
	progress_bar = function()
		return progress_bar(cmd.open, cmd.progress)
	end,
	-- PF-17's A/B: { on = true } has every shown boss bar indicator widget written again in every
	-- update (see force_boss_writes); { on = false } stops it. remove turns it off.
	boss_force_writes = function()
		B.boss_force_writes = cmd.on == true

		local update_swap = find_swap(CLASS.HudElementBossHealth, "update")

		return {
			boss_force_writes = B.boss_force_writes,
			applied = update_swap ~= nil,
			note = update_swap == nil and "install first: the boss update swap applies it" or nil,
		}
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
	-- The timer session (increment 14; see its commands' section).
	timer_rec = function()
		return timer_commands.timer_rec(cmd)
	end,
	timer_dump = function()
		return timer_commands.timer_dump(cmd)
	end,
	hold = function()
		return timer_commands.hold(cmd)
	end,
	pause_kw = function()
		return timer_commands.pause_kw(cmd)
	end,
	peer = function()
		return timer_commands.peer(cmd)
	end,
	glyphs = function()
		return timer_commands.glyphs(cmd)
	end,
	census = function()
		return timer_commands.census(cmd)
	end,
	renewals = function()
		return timer_commands.renewals(cmd)
	end,
}

local handler = handlers[op]

if not handler then
	return encode({ error = "unknown op " .. tostring(op) })
end

return encode(handler())
