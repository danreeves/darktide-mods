-- A boss HUD for the tests: the game's own HudElementBossHealth
-- (scripts/ui/hud/elements/boss_health/hud_element_boss_health.lua with its definitions and settings,
-- and the game's HudHealthBarLogic, UIWidget (its definitions and widgets), EventManager and table
-- utilities), run from a copy of the game's source through Env.new's game_modules, with Healthbars
-- loaded into the same environment and its hooks on the element dispatched as DMF does. No file of
-- the game is in this repository: without a copy the tests that use this world are skipped
-- (t.need_game_source).
--
-- What the element finds here are stand-ins, each for what the element or the mod calls on it
-- (found by running the element, each citing the game line that calls it):
--   * HudElementBase: the repository's stand-in (support/game_modules.lua) plus an init that also
--     builds the element's scenegraph (see "The scenegraph"), _create_widget (hud_element_base.lua:
--     46-54), draw through _draw_widgets (:229-248), as the boss element's own draw reaches its groups
--     through them (hud_element_boss_health.lua:76-84, 388-407), and an update that only honours
--     vanilla's _update_scenegraph flag (:211-220: the scenegraph recomputed at render_settings.scale,
--     then the flag cleared; the animations and set_dirty are left out) and records nothing. Like the
--     shared stand-in, these are a few lines of trivial behaviour written for the world, not the
--     game's file, whose init and draw would need stand-ins of the renderer and the sequence animator.
--   * UIWidget: the game's file, with a draw that records the widget instead of drawing it
--     (ui_widget.lua:712-749) and runs its passes' change functions as the game's draw does (see
--     "The draw"), and stand-ins for what only its draw and its passes read (UIPasses, whose init
--     keeps no data, UIAnimation, InputDevice); UIScenegraph is the world's (see "The scenegraph").
--   * Grudge mark templates: three of the game's names (grudge_marks_templates.lua builds 35 from
--     base_grudge_marks_templates.lua and live_event_saints_grudge_grudge_marks_templates.lua);
--     the element scans them per bar per frame (hud_element_boss_health.lua:595-604).
--   * Managers.state.game_mode: game_mode_name() (hud_element_boss_health.lua:89; Healthbars.lua's
--     Psykhanium check) and game_mode():extension(name), nil: no Havoc (:516). With the compass
--     option also game_mode():get_navigation_handler(): world.navigation, is_active() from its
--     `active` (true at start), as an Expedition's (game_mode_expedition.lua; the compass reads it at
--     its update, hud_element_player_compass.lua:303-314, 319-331); without it the game mode has none.
--   * Managers.state.difficulty:get_minion_max_health(breed_name) (:144): the unit's own max health,
--     so no name gets the "weakened" prefix (:146-149).
--   * Each boss unit's extensions: unit_data_system:breed() (:99); boss_system: display_name()
--     (:137), is_empowered() false (:146, 150), boss_is_depleted_interrupter() (:325), false unless
--     add_boss's depleted option (a captain whose void shield starts depleted, boss_extension.lua:
--     27-31; only where the HUD's machine hosts the mission: a husk's BossExtension has no
--     start_depleted, minion_unit_template.lua:260-270, 466-470);
--     health_system: max_health() (:140), current_health_percent() (:291); buff_system: a fake buff
--     extension (support/fake_buff_extension.lua) of its own, which also answers
--     has_buff_using_buff_template (:596); toughness_system only when asked for (:171, 326).
--   * Managers.ui:get_hud() and its spectator HUD, for Healthbars' teardown (Healthbars.lua's
--     hud_elements).
--   * RESOLUTION_LOOKUP = { scale = 1, width = 1920, height = 1080 } (1080p; the scenegraph's root size).
--
-- The HUDs (ui_hud.lua). world.hud, and with the `spectator` option world.spectator_hud
-- (Managers.ui._spectator_hud), are UIHud stand-ins with element(name) (:271), _elements (by class
-- name, :251-262) and _currently_visible_elements (class name -> bool, :20, 293-306). Each boss
-- element is made with its HUD as parent (class:new(parent, ...), :259; HudElementBase keeps it as
-- _parent, hud_element_base.lua:13), is listed in that HUD's _elements and is visible there. A
-- rebuild keeps this. Occupant stand-ins (the elements that sit above the boss bars), each a table
-- { __class_name =, _parent = <its HUD>, ... } listed in its HUD's _elements and
-- _currently_visible_elements, as the game's are, so a cycle record -> occupant -> _parent ->
-- _elements -> boss element exists as in the game:
--   option compass = true:   world.compass, HudElementPlayerCompass in the own HUD, _show_compass true,
--                            visible (hud_element_player_compass.lua:303-314, 347)
--   option progress = true:  world.progress, HudElementObjectiveProgressBar in the own HUD,
--                            _is_active false (hud_element_objective_progress_bar.lua:76-110, 178-180)
--   option spectator = true: also world.banner, HudElementSpectatorText in the spectator HUD, visible
--                            (hud_elements_spectator.lua:22-29); banner = false leaves it out
--   world:add_occupant(hud, class_name, fields, visible): another one (for example a compass-like
--     one in the spectator HUD); make occupants before the first frame (a reader caches them then).
--   world:set_compass(shown, visible): the compass's _show_compass, and its HUD visibility (default
--     true; false as in the "dead" group, hud_elements_player.lua:42-47, 134-138).
--   world:set_navigation_active(active): the Expedition navigation handler's state (compass option).
--   world:new_own_hud(): the own HUD made again, as the game creates it after a rescue
--     (human_gameplay.lua:514-515; the game destroyed the old one when spectating began, :483-492,
--     505-509, and destroys the spectator HUD at the rescue, :469-477, 541-549). The world destroys its
--     old own boss element here instead and leaves any spectator HUD alone: a new HUD with new
--     occupants (a compass whose _show_compass is unset until world:compass_update(), as before its
--     first update; a progress bar active as the old one was, as its init opens the bar of every
--     active objective that has one, hud_element_objective_progress_bar.lua:18-30) and a new boss
--     element, and every encounter still on started again for it.
--   world:compass_update(): the compass's update decides _show_compass from the navigation handler.
--   world:set_progress(active): the progress bar's _is_active.
--   world:set_banner_visible(visible): the spectator HUD's visibility entry of the banner only.
--   world:set_hud_scale(s): render_settings.scale = RESOLUTION_LOOKUP.scale * s (and inverse_scale),
--     as UIHud applies the HUD scale (ui_hud.lua:317-324); world.hud_scale = s.
--   option before_load = function(world): called before Healthbars' files load, to add to the game.
--   option buffs_on_gameplay_time = true: a frame updates the buff extensions at the environment's
--     gameplay time (Env:set_gameplay_clock), as the game's buffs keep time (state_game.lua:383,
--     426-431), and not at the world's (main) time; add_boss's option timing = "game": the boss's
--     buff extension keeps time as the game's (support/fake_buff_extension.lua).
-- world.render_settings is one table made with the world, passed to every update and draw; pass it to
-- direct handler calls too. world.ui_renderer likewise (its dt is the frame's).
--
-- The scenegraph (option scenegraph = false keeps the shared stand-in's plain table, for the no-node
-- tests). Each element's _ui_scenegraph is built at init from its definitions' scenegraph_definition
-- as UIScenegraph.init_scenegraph does (ui_scenegraph.lua:25-123): every node a deep copy with its
-- name, local_position = its position table (the same table), a world_position table, children
-- lists; the table made strict with the game's table.make_strict_nil_exceptions (an undefined key
-- read or a new key written raises; rawget does not). The world positions are computed once at init
-- without counting. The stand-in UIScenegraph.update_scenegraph(scenegraph, scale) allocates nothing:
-- it adds 1 to world.scenegraph_updates, keeps world.last_scenegraph and world.last_scenegraph_scale,
-- and recomputes every node's world_position in place from its parent's (top / center / bottom and
-- left / center / right alignments; the "fit" root at the resolution / scale, :156-260).
--   world:node(element, id): the node table (rawget); world:node_center(element, id): its centre y
--     and x from its world_position (as of the last recompute) and size: health_bar 101, the
--     extra_anchor_center 3.
--
-- The draw. UIWidget.draw records the widget in world.drawn, then walks its passes as
-- ui_widget.lua:408-454 does for a pass with a change_function: the pass's content (content_id) and
-- style (style_id) tables, their `parent` set to the widget's content / style when unset (:417-426),
-- the visibility (the widget's visible, the content's and the pass content's visible ~= false, the
-- style's visible ~= false, then the visibility_function) and, when visible, change_function(
-- pass_content, style_data, widget.animations, ui_renderer.dt). Only passes with a change function
-- get `parent` (in the game every pass with an id does): indicator widgets have none, so a deep
-- comparison of their styles never meets a cycle.
--
-- Frames. world:frame(dt, { hidden = { element, ... } }) advances time and updates and draws every
-- element but the listed ones (the HUD hiding them: the Tab overlay, a view). world.updated_at[element]
-- is the time of the element's last update (weak keys) and world.update_info[element] = { t =, dt =,
-- active =, count =, reset = } (dt the update's own; active: its _is_active was not false; reset:
-- an update of UIThrottle's bypass, below). world.updated (a boolean, as before) says whether the
-- last frame was due to update. With the `throttle` option each element sums the dt of its frames
-- between updates, and on the frames between it gets HudElementBase.update(element, dt, ...) as
-- UIThrottle calls it (UIThrottle.lua:245-251, read at call time, so a test's wrapper of it runs;
-- world:base_update_hook(fn) installs one as HUDTweaker's normal hook does, HUDTweaker.lua:34-58,
-- and returns its remover). world.Base is HudElementBase. world:set_throttle_bypass(on) (with the
-- `throttle` option) models UIThrottle's bypass (chat, the cursor, a view, its toggle key:
-- UIThrottle.lua:104-153, 234-237): from the next frame on every element updates in every frame with
-- that frame's dt alone, the dt it summed since its last update dropped (pacing_reset, :66-69).
-- From the first call on, each element carries UIThrottle's timer as UIThrottle keeps it
-- (element._ui_throttle_timer): its fps false in a bypass update, the rate's number in a due one.
--
-- The name pass's change function (Healthbars' trampoline, installed by its hook_require on the three
-- static health definitions). Option mark_mover = false: the world takes it off those name passes
-- after every run of Healthbars' hook_require (reloads too), before any element is made from them (a
-- definition another mod replaced); mark_mover = "foreign": the world puts world.foreign_mover
-- there before every run (another mod's; each call counts in world.foreign_calls). Both are no-ops at
-- a Healthbars without the trampoline. world:set_mark_mover(mode) changes the mode later (true: the
-- world no longer interferes, and the next reload's hook_require installs it; a planted foreign
-- function is taken off). world:boss_marks() is Healthbars' persistent "boss_marks" table (or nil),
-- world:mover() its `move` (this load's mover; nil while disabled, after a failure, or before 8i).
-- world:plant_thrower(message) puts a mover there that raises (the first call stamps
-- world.mover_failed_at); world:note_mover_failure() stamps it for a failure the test caused
-- otherwise (a mark style that makes the mover raise). A reload clears the stamp.
--
-- Literal Blight Marks 1.1.1 stand-in: option lbm = "before" | "after", written from what the mod does
-- (Literal Blight Marks.lua), not loaded from it. Its hook_require adds lbm_icon_1..3 texture passes
-- (shown by content.lbm_icon_<i>_on) to the three static health definitions with
-- UIWidget.add_definition_pass (:139-183). Its hook_safe on the element's update runs before or after
-- Healthbars' in world.hooks.update (a reload appends the new load's hooks after it, so "after" flips
-- to before): on a line style's first measure it gives all three line styles lbm_base = font x 4/3,
-- centred alignments and size {0, 0} (:204-214), and then writes text, font size, size
-- {1920, line height} and offset for the lines up to the count only, and each line's icon (size,
-- offset, shown) (:332-381), leaving stale sizes on the others. One boss: the single bar's lines from
-- y 15 in a box min(max(640, 16.5 x need), 1920) wide (:395-405). 2+ bosses: rows of 4 bars, each
-- bar's group placed (every widget of the group, :242-249) at the bar's rank in its row and spacing,
-- its lines from y 11 in a box spacing - 10 wide (:407-436); at bar 3 (group 4, vanilla's on-demand
-- group, which has no grudge_mark_1) it raises, after placing groups 2 and 3, as its line 433 does,
-- so tests with 3+ bosses need protect = true (the error lands in world.errors). The texts are the
-- stand-in's own (BossWorld.LBM_TEXTS by template name; world.lbm_texts, from the lbm_texts option,
-- can be changed at any time) and a text is 10 units per character wide at the line's base size
-- (LBM_CHAR_WIDTH), so the lines are full size unless a test asks for long texts. Every grudge mark
-- template of the world has an icon (its textures taken as loaded). The colours, material values and
-- settings of the mod are left out. world.lbm_hook is its entry in world.hooks.update (active = false
-- switches it off, as DMF's hook_disable would).
--
-- The oracles.
--   world:top_mode(element, group_index) -> under, key, reason, top: whether the group is in the
--     classic layout (the two rows above the bar, the boss name and grudge marks under it) as of the
--     element's last active update, from the world's structure and what the test planted, never from
--     Healthbars' fields: (1) the indicators shown (the setting, the mod enabled, neither Psykhanium
--     flag) and a DoT or a debuff kind on (the settings and the full-debug flag over the status
--     registry's toggles); (2) the group's health widget on health_bar at offset y 0; (3) its
--     Healthbars indicator widget the static definition's (not healthbars_dynamic), on health_bar at
--     offset y 0; (4) no group of bars 3 and up on health_bar below offset y 0 (a lower line: Recolor's
--     lines, LBM's second row); (5) no foreign name planted with world:plant_name_y; (6) the element
--     made while the definitions carried the trampoline by the mark_mover mode, and no mover failure
--     stamped. key: "lift" for a boss with a Toughness bar (add_boss's toughness option, without its
--     depleted option, and its boss extension not removed), else false; nil outside the classic
--     layout. reason: nil in the classic layout, else the first failed condition ("off", "not_top",
--     "indicator", "lower_line", "foreign_name", "no_mover", "foreign_mover", "mover_failed"), or
--     "no_update" / "not_drawn", or "oracle_error: <message>" when a widget a test planted made the
--     oracle raise (it runs protected). top: the group is on the top line (conditions 1 and 2), so it
--     reserves rows there. Condition 4 is Healthbars.lua's rule (boss_lower_line: the groups of bars 3
--     and up), not every drawn group: groups 1-3 are never another mod's lower line.
--   world:top_state(element): that snapshot { t, active, shown, dots, debuffs, rows (2, 1 or 0),
--     num_bars, lower, modes = { [group_index] = { under, key, reason, top } } };
--     world:top_state_now(element) and world:top_mode_now(element, group_index) compute it now.
--   world:plant_name_y(element, group_index, y): writes a foreign name offset y (-48, vanilla's, is
--     not foreign; nil only clears the record); world:planted_name_y(element, group_index).
--   Mark bases, an observer independent of Healthbars' fields: per health widget with grudge marks
--     and per style (grudge_mark_1..3, lbm_icon_1..3) a base and a post-draw y. Right before each
--     element's draw it compares each offset y with the y after its last draw: a different value is a
--     fresh write since (vanilla's update, the LBM stand-in, a planted writer, a restore) and becomes
--     the base; an equal one means nobody wrote, and the base stays (after world:kill, and on slots
--     beyond the count, which vanilla and LBM do not write, hud_element_boss_health.lua:277-283,
--     633-647; Literal Blight Marks.lua:352-379). Right after the draw it takes the post-draw y. A
--     style's first base is its definition's (15 on the single bar). Running before the draw rather
--     than as the last update hook also sees writes on frames without an update (UIThrottle's
--     HudElementBase.update). A direct mover call between frames counts as a fresh write.
--     world:mark_base(element, group_index, style_id) -> base, post_draw.
--
-- DMF's hooks: Healthbars' hook_safe handlers on HudElementBossHealth run after the method, in the
-- order the mod registered them, while the mod is enabled (dmf/scripts/mods/dmf/modules/core/
-- hooks.lua:164-206), with errors raised (DMF would log them) so a test fails on one; with the
-- `protect` option they run protected, as DMF runs them (hooks.lua:181-186, safe_calls.lua:66-72),
-- and their errors go to world.errors. A normal hook on the element is an error (the world does not
-- dispatch one). Its hook_require on the definitions runs when the element's file requires them and,
-- for a mod loaded later (a reload), at once on the loaded table, as DMF's does.
--
-- BossWorld.new(t, options) needs the game source (it skips the test otherwise). Options:
--   settings  = settings over the mod's defaults. The boss numbers are off unless they turn them on, so
--               that every other test has the game's names (test_boss_numbers.lua tests the numbers)
--   enabled   = true: the mod starts as DMF starts it, with on_enabled after every load of its files,
--               the first one before the boss element's class is loaded; and every new HUD sends
--               event_player_hud_created once its elements are made, before the encounters start again
--               in it (ui_manager.lua:464-494; boss_extension.lua:80-84)
--   mode      = the game mode's name (default "coop_complete_objective")
--   spectator = true: a spectator HUD with its own element (and a banner, see above) as well
--   banner    = false: no banner in the spectator HUD
--   compass, progress = true: the occupant stand-ins above
--   scenegraph = false: no scenegraph (above)
--   mark_mover = false | "foreign": above
--   lbm       = "before" | "after": the Literal Blight Marks stand-in; lbm_texts = { [template] = text }
--   recolor   = { lines = r, columns = c }: groups appended to every element as Recolor Boss Health
--               Bars has them (deep copies of the double bar's left and right definitions; bar b,
--               counted from 0 in rows of c, at x -/+335 per column pair and y 55 per row, groups 2
--               and 3 being vanilla's own), and _max_health_bars raised to r * c
--   max_bars  = the element's _max_health_bars (another mod's setting; default the game's)
--   throttle  = k: elements update every k-th frame with the frames' summed dt (UIThrottle), and
--               draw every frame (world.updated: whether the last frame updated them)
--   protect   = true: the hooks run protected (see above)
--   size_extra = false: Healthbars loads while the boss health settings have no size_extra (the
--               on-demand bars' size, new in Darktide 1.14), which vanilla's own definitions of
--               1.14.2 read, so it is taken away for Healthbars' load only
--   name_width = function(text, style): the drawn width of a boss name, through
--               UIRenderer.styled_text_size, which the stand-in renderer module of the core file
--               then has (ui_renderer.lua:1152-1179 returns the width first); it may throw or return
--               anything. Without it the module has no styled_text_size, so the top bars keep their
--               two rows, as before Healthbars measured the names
--   sources   = Env.new's: text that runs instead of a mod file (mutants)
--
-- world.created[name] counts the widgets every element made under that name; world.measures lists
-- the mod's name measurements ({ text =, font_size =, renderer = }) in order. world.destroy_spectator()
-- drops the spectator HUD with everything the world held of it.

local BossWorld = {}

BossWorld.__index = BossWorld

local BOSS_DIR = "scripts/ui/hud/elements/boss_health/"

BossWorld.ELEMENT_PATH = BOSS_DIR .. "hud_element_boss_health"
BossWorld.DEFINITIONS_PATH = BOSS_DIR .. "hud_element_boss_health_definitions"
BossWorld.SETTINGS_PATH = BOSS_DIR .. "hud_element_boss_health_settings"

-- The game's files the world runs.
BossWorld.GAME_MODULES = {
	BossWorld.ELEMENT_PATH,
	BossWorld.DEFINITIONS_PATH,
	BossWorld.SETTINGS_PATH,
	BOSS_DIR .. "hud_element_boss_toughness_settings",
	BOSS_DIR .. "hud_element_boss_name_settings",
	"scripts/ui/hud/elements/hud_health_bar_logic",
	"scripts/ui/default_pass_values",
	"scripts/ui/default_pass_styles",
}

-- Three of the game's grudge mark templates (names only; base_grudge_marks_templates.lua).
BossWorld.GRUDGE_TEMPLATES = {
	{ name = "grudge_mark_life_steal", buff_name = "grudge_mark_life_steal",
		loc_string = "loc_grudge_marks_life_steal" },
	{ name = "grudge_mark_stagger_immunity", buff_name = "grudge_mark_stagger_immunity",
		loc_string = "loc_grudge_marks_stagger_immunity" },
	{ name = "grudge_mark_health_regeneration", buff_name = "grudge_mark_health_regeneration",
		loc_string = "loc_grudge_marks_health_regeneration" },
}

-- The class names of the occupant stand-ins (hud_elements_player.lua:129-142; hud_elements_spectator.lua).
BossWorld.COMPASS = "HudElementPlayerCompass"
BossWorld.PROGRESS = "HudElementObjectiveProgressBar"
BossWorld.BANNER = "HudElementSpectatorText"

-- The Literal Blight Marks stand-in's line texts per grudge mark template: the stand-in's own words
-- (the mod's are its localization's), all with an icon, as every template of the world has one there.
BossWorld.LBM_TEXTS = {
	grudge_mark_life_steal = "Heals on hits",
	grudge_mark_stagger_immunity = "Never staggers",
	grudge_mark_health_regeneration = "Regenerates",
}

-- Breeds with what the element and Healthbars read (scripts/settings/breed/breeds/, game 1.14.2).
-- boss_health_bar_priority: only the twins (5) and the ritual daemonhost (10) set it; the captains
-- and twins set ignore_weakened_boss_name.
local function breed(name, tags, extra)
	local result = { name = name, display_name = "loc_breed_display_name_" .. name, tags = tags,
		hit_zone_weakspot_types = {} }

	for k, v in pairs(extra or {}) do
		result[k] = v
	end

	return result
end

BossWorld.BREEDS = {
	-- chaos_plague_ogryn_breed.lua, chaos_beast_of_nurgle_breed.lua, chaos_spawn_breed.lua
	plague_ogryn = breed("chaos_plague_ogryn", { minion = true, monster = true }),
	beast_of_nurgle = breed("chaos_beast_of_nurgle", { minion = true, monster = true }),
	chaos_spawn = breed("chaos_spawn", { minion = true, monster = true }),
	-- renegade_captain_breed.lua:46
	captain = breed("renegade_captain", { minion = true, captain = true }, { ignore_weakened_boss_name = true }),
	-- renegade_twin_captain_breed.lua:30, 44
	twin = breed("renegade_twin_captain", { minion = true, captain = true },
		{ boss_health_bar_priority = 5, ignore_weakened_boss_name = true }),
	-- An elite: no boss bar indicators (HealthbarsCore.lua's boss breed check).
	executor = breed("renegade_executor", { minion = true, elite = true }),
	-- A stand-in for an elite with a boss bar: Flak, so Brittleness applies, and a Weapon Malfunction
	-- breed (HealthbarsStatus.lua:269-285). No boss of 1.14.2 can show Weapon Malfunction, so this is
	-- the only way to the registry's 16 indicators on one bar.
	jammed_gunner = breed("renegade_gunner", { minion = true, elite = true },
		{ armor_type = "armored", trigger_boss_health_bar_on_aggro = true }),
}

local MOD_DIR = "Healthbars/scripts/mods/Healthbars/"

-- Recolor Boss Health Bars' spacing (x per column pair, y per row).
local RECOLOR_X, RECOLOR_Y = 335, 55

-- Vanilla's name offset y on the top bars (hud_element_boss_health_definitions.lua:31-39).
local NAME_Y = -48

-- The mark styles the observer follows: vanilla's grudge mark texts (definitions:60-80) and Literal
-- Blight Marks' icons (Literal Blight Marks.lua:58-66).
local MARK_STYLE_IDS = { "grudge_mark_1", "grudge_mark_2", "grudge_mark_3", "lbm_icon_1", "lbm_icon_2", "lbm_icon_3" }

-- Literal Blight Marks 1.1.1's layout numbers (Literal Blight Marks.lua:7-26) and the stand-in's
-- fake text width per character at a line's base size.
local LBM_SLOTS = 3
local LBM_TEXT_SCALE, LBM_ICON_SCALE, LBM_GAP_SCALE, LBM_LINE_GAP = 4 / 3, 1.2, 0.4, 4
local LBM_BIG_WIDTH, LBM_MIN_SIZE, LBM_SCREEN_WIDTH = 640, 16.5, 1920
local LBM_GAME_SPACING, LBM_BAR_GAP, LBM_PER_ROW, LBM_ROW_HEIGHT = 335, 10, 4, 150
local LBM_RANKS = { { 1 }, { 1, 2 }, { 2, 3, 1 }, { 2, 3, 1, 4 } }
local LBM_BIG_FIRST_Y, LBM_SMALL_FIRST_Y = 15, 11
local LBM_CHAR_WIDTH = 10
local LBM_TEXT_IDS, LBM_ICON_IDS, LBM_SHOW_IDS = {}, {}, {}

for i = 1, LBM_SLOTS do
	LBM_TEXT_IDS[i] = "grudge_mark_" .. i
	LBM_ICON_IDS[i] = "lbm_icon_" .. i
	LBM_SHOW_IDS[i] = "lbm_icon_" .. i .. "_on"
end

local function merge(base, over)
	local result = {}

	for k, v in pairs(base or {}) do
		result[k] = v
	end

	for k, v in pairs(over or {}) do
		result[k] = v
	end

	return result
end

local function weak_keys()
	return setmetatable({}, { __mode = "k" })
end

-- Whether `value` is in the array `list` (nil: no).
local function listed(list, value)
	if list then
		for i = 1, #list do
			if list[i] == value then
				return true
			end
		end
	end

	return false
end

-- The world's UIScenegraph: init_scenegraph builds an element's scenegraph (not counted),
-- update_scenegraph recomputes it in place (counted). See the header.
local function scenegraph_module(world, env)
	local G = env.G
	local UIScenegraph = {}

	-- A child's world position from its parent's and both sizes (the engine's
	-- scenegraph_update_children, ui_scenegraph.lua:249-255, with the alignments of :127-145), then its
	-- own children's. Allocates nothing.
	local function place_children(parent_position, children, num_children, parent_w, parent_h)
		for i = 1, num_children do
			local node = children[i]
			local local_position, world_position, size = node.local_position, node.world_position, node.size
			local w, h = size[1], size[2]
			local x, y = parent_position[1] + local_position[1], parent_position[2] + local_position[2]
			local horizontal, vertical = node.horizontal_alignment, node.vertical_alignment

			if horizontal == "center" then
				x = x + (parent_w - w) * 0.5
			elseif horizontal == "right" then
				x = x + parent_w - w
			end

			if vertical == "center" then
				y = y + (parent_h - h) * 0.5
			elseif vertical == "bottom" then
				y = y + parent_h - h
			end

			world_position[1], world_position[2], world_position[3] = x, y, parent_position[3] + local_position[3]

			local grandchildren = node.children

			if grandchildren then
				place_children(world_position, grandchildren, node.num_children, w, h)
			end
		end
	end

	-- The roots ("fit", or no parent and no scale: the resolution over the scale, :186-206), then down.
	local function place(scenegraph, scale)
		local roots = rawget(scenegraph, "hierarchical_scenegraph")

		if not roots then
			return
		end

		local lookup = G.RESOLUTION_LOOKUP
		local inverse = 1 / (scale or lookup.scale)
		local w, h = lookup.width * inverse, lookup.height * inverse

		for i = 1, rawget(scenegraph, "n_hierarchical_scenegraph") do
			local node = roots[i]
			local local_position, world_position = node.local_position, node.world_position

			world_position[1], world_position[2], world_position[3] = local_position[1], local_position[2],
				local_position[3]

			local children = node.children

			if children then
				place_children(world_position, children, node.num_children, w, h)
			end
		end
	end

	-- A child without a size takes a copy of its parent's; a negative one is relative to it
	-- (ui_scenegraph.lua:77-89).
	local function size_children(node)
		local children = node.children

		for i = 1, node.num_children or 0 do
			local child = children[i]
			local size = child.size or { node.size[1], node.size[2] }

			if (size[1] or 0) < 0 then
				size[1] = size[1] + node.size[1]
			else
				size[1] = size[1] or 0
			end

			if (size[2] or 0) < 0 then
				size[2] = size[2] + node.size[2]
			else
				size[2] = size[2] or 0
			end

			child.size = size
			size_children(child)
		end
	end

	-- ui_scenegraph.lua:25-123 for the world: no static scenegraphs, positions computed once, not
	-- counted as an update.
	UIScenegraph.init_scenegraph = function(definition, scale)
		local scenegraph = {}
		local roots, num_roots = {}, 0

		for name, node in pairs(definition) do
			local copy = env.deep_clone(node)

			copy.name = name
			copy.local_position = copy.position or { 0, 0, 0 }
			copy.world_position = { 0, 0, 0 }
			scenegraph[name] = copy
		end

		for _, node in pairs(scenegraph) do
			local parent = node.parent and scenegraph[node.parent]

			if parent then
				local n = (parent.num_children or 0) + 1

				parent.children = parent.children or {}
				parent.children[n], parent.num_children = node, n
			elseif not node.parent then
				num_roots = num_roots + 1
				roots[num_roots] = node
			end
		end

		for i = 1, num_roots do
			roots[i].size = roots[i].size or { 0, 0 }
			size_children(roots[i])
		end

		scenegraph.n_hierarchical_scenegraph = num_roots
		scenegraph.hierarchical_scenegraph = roots
		scenegraph.is_static = false
		place(scenegraph, scale)

		return G.table.make_strict_nil_exceptions(scenegraph)
	end

	-- ui_scenegraph.lua:156-260, counted. world.last_scenegraph(_scale) keep the arguments.
	UIScenegraph.update_scenegraph = function(scenegraph, scale)
		world.scenegraph_updates = world.scenegraph_updates + 1
		world.last_scenegraph, world.last_scenegraph_scale = scenegraph, scale
		place(scenegraph, scale)
	end

	return UIScenegraph
end

-- The boss world's UIWidget (the game's own, with a draw that records and runs change functions),
-- UIScenegraph and HudElementBase (the repository's stand-in with what the boss element also calls).
local function install_ui_stand_ins(world, env)
	local shared = dofile(env.root .. "tests/Healthbars/support/game_modules.lua")

	-- What the game's ui_widget.lua requires, for the parts the world runs (create_definition,
	-- add_definition_pass, init): the pass defaults are the game's; a pass's init (ui_widget.lua:19)
	-- keeps no data; the animations and input device are read only by draw.
	env.modules["scripts/managers/ui/ui_passes"] = function()
		local pass = {
			init = function()
				return nil
			end,
		}

		return setmetatable({}, {
			__index = function()
				return pass
			end,
		})
	end

	for _, path in ipairs({ "scripts/managers/ui/ui_animation", "scripts/managers/input/input_device" }) do
		env.modules[path] = function()
			return {}
		end
	end

	env.modules["scripts/managers/ui/ui_scenegraph"] = function(e)
		return scenegraph_module(world, e)
	end

	env.modules["scripts/managers/ui/ui_widget"] = function(e)
		local UIWidget = e:load_game("scripts/managers/ui/ui_widget")

		-- Records the widget in world.drawn; BossWorld.drawn_passes tells which of its passes draw
		-- (ui_widget.lua:712-749 draws them). Then the passes' change functions, as the game's draw
		-- runs them (ui_widget.lua:408-454; see the header): only passes with one are looked at.
		UIWidget.draw = function(widget, ui_renderer)
			local drawn = world.drawn

			drawn[#drawn + 1] = widget

			local passes = widget.passes
			local content, style = widget.content, widget.style
			local visible = widget.visible

			-- :714, 735-739: no gamepad here, so a widget disabled with the gamepad draws.
			if content.disable_with_gamepad then
				visible = true
			end

			for i = 1, #passes do
				local pass = passes[i]
				local change_function = pass.change_function

				if change_function then
					local content_id, style_id = pass.content_id, pass.style_id
					local pass_content = content_id and content[content_id] or content

					if content_id and not pass_content.parent then
						pass_content.parent = content
					end

					local style_data = style_id and style[style_id] or style

					if style_id and not style_data.parent then
						style_data.parent = style
					end

					local pass_visible = visible

					if pass_visible and (content.visible == false or content_id and pass_content.visible == false) then
						pass_visible = false
					end

					if pass_visible and style_data.visible == false then
						pass_visible = false
					end

					if pass_visible and pass.visibility_function then
						pass_visible = pass.visibility_function(pass_content, style_data)
					end

					if pass_visible then
						change_function(pass_content, style_data, widget.animations, ui_renderer and ui_renderer.dt)
					end
				end
			end
		end

		return UIWidget
	end

	env.modules["scripts/ui/hud/elements/hud_element_base"] = function(e)
		local HudElementBase = shared["scripts/ui/hud/elements/hud_element_base"](e)
		local UIWidget = e.G.require("scripts/managers/ui/ui_widget")
		local UIScenegraph = e.G.require("scripts/managers/ui/ui_scenegraph")
		local shared_init = HudElementBase.init

		-- hud_element_base.lua:10-21: the shared stand-in's fields, and the scenegraph
		-- (_create_scenegraph, :23-28) unless the scenegraph option is false.
		HudElementBase.init = function(self, parent, draw_layer, start_scale, definitions)
			shared_init(self, parent, draw_layer, start_scale, definitions)

			if world.options.scenegraph ~= false then
				self._ui_scenegraph = UIScenegraph.init_scenegraph(definitions.scenegraph_definition, start_scale)
			end
		end

		-- hud_element_base.lua:46-54. The world remembers each widget's definition, for a fresh write,
		-- and counts the widgets made per name.
		HudElementBase._create_widget = function(self, name, definition)
			local widget = UIWidget.init(name, definition)

			self._widgets_by_name[name] = widget
			widget.dirty = true
			world.definition_of[widget] = definition
			world.created[name] = (world.created[name] or 0) + 1

			return widget
		end

		-- hud_element_base.lua:211-223: vanilla's own recompute when _update_scenegraph is set, at the
		-- render settings' scale; the animations and set_dirty are left out. Unlike the shared stand-in
		-- it records no call: a record would keep the element, and with it its widgets, for the rest of
		-- the test. The boss element calls it at the end of its update (hud_element_boss_health.lua:385);
		-- the world's throttle calls it on the frames between updates, as UIThrottle does.
		HudElementBase.update = function(self, dt, t, ui_renderer, render_settings, input_service)
			if self._update_scenegraph then
				UIScenegraph.update_scenegraph(self._ui_scenegraph, render_settings and render_settings.scale)
				self._update_scenegraph = nil
			end
		end

		-- hud_element_base.lua:229-237 (the renderer's begin and end pass left out).
		HudElementBase.draw = function(self, dt, t, ui_renderer, render_settings, input_service)
			render_settings.start_layer = self._draw_layer
			self:_draw_widgets(dt, t, input_service, ui_renderer, render_settings)
		end

		-- hud_element_base.lua:239-248.
		HudElementBase._draw_widgets = function(self, dt, t, input_service, ui_renderer, render_settings)
			local widgets = self._widgets

			for i = 1, #widgets do
				UIWidget.draw(widgets[i], ui_renderer)
			end
		end

		-- hud_element_base.lua:262-277 (no widget of the base list to destroy).
		HudElementBase.destroy = function(self, ui_renderer)
			self:_unregister_events()
			self.destroyed = true
		end

		return HudElementBase
	end
end

-- The units' extensions, the managers and the globals the element reads.
local function install_game(world, env)
	local G = env.G

	-- scripts/foundation/utilities/settings.lua:7-9 returns the table as it is; the settings files
	-- call it.
	G.settings = function(_, data)
		return data
	end
	-- Read by the game's table utilities (table.lua:1252), and ferror by its strict tables (:1264-1276).
	G.StrictNil = {}

	if rawget(G, "ferror") == nil then
		G.ferror = function(format, ...)
			error(string.format(format, ...), 2)
		end
	end

	env:load_game("scripts/foundation/utilities/table")
	-- 1080p at a resolution scale of 1; the HUD scale goes into the render settings (set_hud_scale).
	G.RESOLUTION_LOOKUP = { scale = 1, width = 1920, height = 1080 }

	env.modules["scripts/settings/boss/grudge_marks/grudge_marks_templates"] = function()
		return BossWorld.GRUDGE_TEMPLATES
	end
	-- Required by hud_element_boss_health.lua:9; the file reads nothing of it.
	env.modules["scripts/settings/ui/ui_settings"] = function()
		return {}
	end

	local EventManager = env:load_game("scripts/managers/event/event_manager")

	G.Managers.event = EventManager:new()
	G.Managers.state.game_mode = {
		game_mode_name = function()
			return world.mode
		end,
		game_mode = function()
			return world.game_mode
		end,
	}
	world.game_mode = {
		extension = function()
			return nil
		end,
	}

	if world.options.compass then
		world.navigation = {
			active = true,
			is_active = function(self)
				return self.active
			end,
		}
		world.game_mode.get_navigation_handler = function()
			return world.navigation
		end
	end
	G.Managers.state.difficulty = {
		get_minion_max_health = function(_, breed_name)
			return world.max_health[breed_name] or 1000
		end,
	}
	G.Managers.ui = {
		get_hud = function()
			return world.hud
		end,
	}
end

-- A HUD that holds its elements by class name, as UIHud does (ui_hud.lua:20, 251-271), with their
-- visibility.
local function new_hud()
	return {
		_elements = {},
		_currently_visible_elements = {},
		element = function(self, name)
			return self._elements[name]
		end,
	}
end

-- DMF's dispatch of the mod's hook_safe handlers on the element's class: after the method, in the
-- order registered, while the hook and the mod are enabled. After the update's hooks the world keeps
-- its own record of the update (BossWorld:after_update).
local function dispatch(world, method)
	local Element = world.Element

	if world.originals[method] then
		return
	end

	local original = Element[method]
	local hooks = {}
	local is_update = method == "update"

	world.originals[method] = original
	world.hooks[method] = hooks
	Element[method] = function(self, ...)
		original(self, ...)

		for i = 1, #hooks do
			local hook = hooks[i]

			if hook.active and hook.mod._enabled ~= false then
				if world.options.protect then
					local ok, err = pcall(hook.fn, self, ...)

					if not ok then
						world.errors[#world.errors + 1] = err
					end
				else
					hook.fn(self, ...)
				end
			end
		end

		if is_update then
			world:after_update(self, ...)
		end
	end
end

-- The mod's hooks on the element from its calls so far, and the switches of single hooks
-- (hook_enable, hook_disable), each once.
local function install_hooks(world, env, mod)
	for i = 1, #env.calls do
		local call = env.calls[i]
		local on_element = call.mod == mod._name and call.args[1] == "HudElementBossHealth" and not world.installed[call]

		if on_element and (call.kind == "hook_enable" or call.kind == "hook_disable") then
			world.installed[call] = true

			for _, hook in ipairs(world.hooks[call.args[2]] or {}) do
				if hook.mod == mod then
					hook.active = call.kind == "hook_enable"
				end
			end
		elseif on_element and call.kind == "hook_safe" then
			world.installed[call] = true
			dispatch(world, call.args[2])

			local hooks = world.hooks[call.args[2]]

			hooks[#hooks + 1] = { mod = mod, fn = call.args[3], active = true, call = call }
		elseif call.kind == "hook" and call.args[1] == "HudElementBossHealth" then
			error("boss_world: a normal hook on HudElementBossHealth, which the world does not dispatch")
		end
	end
end

-- The mod's hook_require callbacks on the definitions, in the order registered.
local function definitions_hooks(world, env, mod)
	local list = {}

	for i = 1, #env.calls do
		local call = env.calls[i]

		if call.kind == "hook_require" and call.args[1] == BossWorld.DEFINITIONS_PATH and
			call.mod == mod._name then
			list[#list + 1] = call.args[2]
		end
	end

	return list
end

-- The three static health definitions, each with its name pass (style_id "text", definitions:211-217).
local function health_definitions(definitions)
	local list = {}

	for _, key in ipairs({ "single_target_widget_definitions", "left_double_target_widget_definitions",
		"right_double_target_widget_definitions" }) do
		local group = definitions[key]
		local health = group and group.health

		if health then
			list[#list + 1] = health
		end
	end

	return list
end

local function name_pass(definition)
	for _, pass in ipairs(definition.passes or {}) do
		if pass.style_id == "text" then
			return pass
		end
	end

	return nil
end

-- The mark_mover modes on the definitions' name passes (see the header): "foreign" before
-- Healthbars' hook_require, "none" after it.
local function plant_foreign_movers(world, definitions)
	for _, health in ipairs(health_definitions(definitions)) do
		local pass = name_pass(health)

		if pass then
			pass.change_function = world.foreign_mover
		end
	end

	world.foreign_planted = true
end

local function remove_movers(world, definitions)
	for _, health in ipairs(health_definitions(definitions)) do
		local pass = name_pass(health)

		if pass and pass.change_function ~= nil then
			pass.change_function = nil
			world.movers_removed = world.movers_removed + 1
		end
	end
end

-- Literal Blight Marks' hook_require (Literal Blight Marks.lua:139-183): three icon textures after the
-- grudge mark passes of each static health definition, each drawn while its content flag is set.
local function lbm_icon_visible(content, style)
	return content[style.lbm_show_id]
end

local function lbm_add_icon_passes(env, definitions)
	local UIWidget = env.G.require("scripts/managers/ui/ui_widget")

	for _, health in ipairs(health_definitions(definitions)) do
		local style = health.style

		if style and style.grudge_mark_1 and not style.lbm_icon_1 then
			for i = 1, LBM_SLOTS do
				UIWidget.add_definition_pass(health, {
					pass_type = "texture",
					value = "content/ui/materials/base/ui_default_base",
					value_id = LBM_ICON_IDS[i],
					style_id = LBM_ICON_IDS[i],
					style = {
						horizontal_alignment = "center",
						vertical_alignment = "center",
						lbm_show_id = LBM_SHOW_IDS[i],
						offset = { 0, 0, 3 },
						size = { 0, 0 },
						color = { 255, 255, 255, 255 },
					},
					visibility_function = lbm_icon_visible,
				})
			end
		end
	end
end

-- Healthbars' hook_require on the definitions (and, with the options, the stand-ins' changes around
-- it): at the element file's require, and again on the loaded table at a reload.
local function run_definitions_hooks(world, env, definitions, first)
	local lbm = world.options.lbm

	if first and lbm == "before" then
		lbm_add_icon_passes(env, definitions)
	end

	if world.mover_mode == "foreign" then
		plant_foreign_movers(world, definitions)
	end

	for _, hook in ipairs(definitions_hooks(world, env, env.mod)) do
		hook(definitions)
	end

	if world.mover_mode == "none" then
		remove_movers(world, definitions)
		world.definitions_mover = "none"
	else
		world.definitions_mover = world.foreign_planted and "foreign" or "ok"
	end

	if first and lbm == "after" then
		lbm_add_icon_passes(env, definitions)
	end
end

-- The Literal Blight Marks stand-in's measure of one bar (Literal Blight Marks.lua:251-330): its line
-- styles prepared on the first measure (:204-214), and the lines' texts, widths and need.
local function lbm_measure(world, widget, target)
	local style = widget.style

	if not style.lbm_icon_1 then
		return 0
	end

	local first = style.grudge_mark_1

	if not first.lbm_base then
		for i = 1, LBM_SLOTS do
			local text_style = style[LBM_TEXT_IDS[i]]

			text_style.lbm_base = text_style.font_size * LBM_TEXT_SCALE
			text_style.horizontal_alignment, text_style.vertical_alignment = "center", "center"
			text_style.text_horizontal_alignment, text_style.text_vertical_alignment = "center", "center"
			text_style.size = { 0, 0 }
		end
	end

	local lines = world.lbm_lines[widget]

	if not lines then
		lines = { texts = {}, widths = {}, icons = {}, count = 0, need = 0 }
		world.lbm_lines[widget] = lines
	end

	local templates = world.G.require("scripts/settings/boss/grudge_marks/grudge_marks_templates")
	local indices = target.grudge_mark_template_indices
	local count = math.min(target.num_grudge_marks or 0, LBM_SLOTS)
	local base = first.lbm_base
	local need = 0

	for i = 1, count do
		local index = indices and indices[i]
		local template = index and templates[index]
		local text = template and (world.lbm_texts[template.name] or template.name) or ""
		local width = LBM_CHAR_WIDTH * #text

		lines.texts[i], lines.widths[i], lines.icons[i] = text, width, template ~= nil
		need = math.max(need, (template and LBM_ICON_SCALE + LBM_GAP_SCALE or 0) + width / base)
	end

	lines.count, lines.need = count, need

	return need
end

-- Its layout of one bar's lines (Literal Blight Marks.lua:332-381): text, font size, size and offset
-- of the lines up to the count, and their icons; the lines beyond only hidden.
local function lbm_layout(world, widget, box_width, first_y)
	local lines = world.lbm_lines[widget]

	if not lines then
		return
	end

	local content, style = widget.content, widget.style
	local first = style.grudge_mark_1
	local base = first.lbm_base
	local base_x = first.grudge_mark_base_offset_x or 0
	local size = math.min(base, box_width / lines.need)
	local icon_size = size * LBM_ICON_SCALE
	local gap = size * LBM_GAP_SCALE
	local line_height = icon_size + LBM_LINE_GAP

	for i = 1, LBM_SLOTS do
		if i <= lines.count then
			local text_style = style[LBM_TEXT_IDS[i]]
			local text_width = lines.widths[i] * size / base
			local y = first_y + (i - 1) * line_height
			local icon = lines.icons[i]
			local group_width = icon and icon_size + gap + text_width or text_width

			content[LBM_TEXT_IDS[i]] = lines.texts[i]
			text_style.font_size = size
			text_style.size[1], text_style.size[2] = LBM_SCREEN_WIDTH, line_height
			text_style.offset[1] = base_x + (group_width - text_width) * 0.5
			text_style.offset[2] = y

			if icon then
				local icon_style = style[LBM_ICON_IDS[i]]

				icon_style.size[1], icon_style.size[2] = icon_size, icon_size
				icon_style.offset[1], icon_style.offset[2] = base_x - group_width * 0.5 + icon_size * 0.5, y
				content[LBM_SHOW_IDS[i]] = true
			else
				content[LBM_SHOW_IDS[i]] = false
			end
		else
			content[LBM_SHOW_IDS[i]] = false
		end
	end
end

-- Its hook_safe on the element's update (Literal Blight Marks.lua:383-437).
local function lbm_update(world, self)
	if not self._is_active then
		return
	end

	local targets = self._active_targets_array
	local num_targets = #targets
	local groups = self._widget_groups
	local num_bars = math.min(num_targets, self._max_health_bars)
	local HEALTH_ALIVE = world.G.HEALTH_ALIVE

	if num_targets == 1 then
		local group = groups[1]

		if group and HEALTH_ALIVE[targets[1].unit] then
			local need = lbm_measure(world, group.health, targets[1])

			lbm_layout(world, group.health, math.min(math.max(LBM_BIG_WIDTH, LBM_MIN_SIZE * need), LBM_SCREEN_WIDTH),
				LBM_BIG_FIRST_Y)
		end

		return
	end

	local row_needs = world.lbm_row_needs

	for k in pairs(row_needs) do
		row_needs[k] = nil
	end

	for i = 1, num_bars do
		local group = groups[i + 1]
		local target = targets[i]

		if group and HEALTH_ALIVE[target.unit] then
			local row = math.ceil(i / LBM_PER_ROW)

			row_needs[row] = math.max(row_needs[row] or 0, lbm_measure(world, group.health, target))
		end
	end

	for i = 1, num_bars do
		local group = groups[i + 1]
		local target = targets[i]

		if group and HEALTH_ALIVE[target.unit] then
			local health = group.health
			local row = math.ceil(i / LBM_PER_ROW)
			local row_start = (row - 1) * LBM_PER_ROW
			local in_row = math.min(num_bars - row_start, LBM_PER_ROW)
			local room = in_row > 2 and LBM_SCREEN_WIDTH / in_row or in_row == 2 and LBM_GAME_SPACING or LBM_BIG_WIDTH
			local spacing = math.min(math.max(room, LBM_MIN_SIZE * row_needs[row] + LBM_BAR_GAP), LBM_SCREEN_WIDTH / in_row)
			local centre = (LBM_RANKS[in_row][i - row_start] - (in_row + 1) * 0.5) * spacing
			-- Vanilla's on-demand groups (bars 3-6) have no grudge_mark_1: this raises at bar 3, as the mod's
			-- line 433 does, after groups 2 and 3 are placed.
			local x = centre - (health.style.grudge_mark_1.grudge_mark_base_offset_x or 0)
			local y = (row - 1) * LBM_ROW_HEIGHT

			for _, widget in pairs(group) do
				local offset = widget.offset

				offset[1], offset[2] = x, y
			end

			lbm_layout(world, health, spacing - LBM_BAR_GAP, LBM_SMALL_FIRST_Y)
		end
	end
end

-- Loads Healthbars.lua with env.mod, keeping the core file it loads first, Healthbars.lua's own
-- (world.Core), and, for this load, how many times mod:io_dofile ran each file and what its first
-- run returned (world.io_dofiles and world.io_dofile_results, by the path as the caller names it).
local function load_mod(world, env)
	local mod = env.mod
	local io_dofile = mod.io_dofile
	local counts, results = {}, {}

	world.io_dofiles, world.io_dofile_results = counts, results
	mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")
	mod.io_dofile = function(self, path)
		local result = io_dofile(self, path)

		counts[path] = (counts[path] or 0) + 1

		if counts[path] == 1 then
			results[path] = result

			if path == MOD_DIR .. "HealthbarsCore" then
				world.Core = result
			end
		end

		return result
	end
	env:load(MOD_DIR .. "Healthbars.lua")

	return mod
end

function BossWorld.new(t, options)
	t.need_game_source()
	options = options or {}

	local Parity = dofile(t.root .. "tests/Healthbars/support/status_parity.lua")
	local settings = merge(merge(Parity.defaults(t), { boss_healthbar_numbering = "off" }), options.settings)
	local world = setmetatable({
		t = t,
		mode = options.mode or "coop_complete_objective",
		options = options,
		units = {},
		order = {},
		max_health = {},
		drawn = {},
		definition_of = weak_keys(),
		created = {},
		measures = {},
		updated = false,
		updated_at = weak_keys(),
		update_info = weak_keys(),
		pending_dt = weak_keys(),
		throttle_bypass = nil,
		top_snapshot = weak_keys(),
		element_mover = weak_keys(),
		planted_names = weak_keys(),
		mark_observer = weak_keys(),
		lbm_lines = weak_keys(),
		lbm_row_needs = {},
		lbm_texts = merge(BossWorld.LBM_TEXTS, options.lbm_texts),
		errors = {},
		originals = {},
		hooks = {},
		installed = {},
		frame_index = 0,
		update_dt = 0,
		now = 0,
		hud_scale = 1,
		scenegraph_updates = 0,
		last_scenegraph = false,
		last_scenegraph_scale = false,
		mover_mode = options.mark_mover == false and "none" or options.mark_mover == "foreign" and "foreign" or "ok",
		definitions_mover = "ok",
		foreign_planted = false,
		foreign_calls = 0,
		movers_removed = 0,
		mover_failed_at = nil,
		ui_renderer = { dt = 0, scale = 1, inverse_scale = 1 },
		render_settings = { scale = 1, inverse_scale = 1, start_layer = 0 },
		Fake = dofile(t.root .. "tests/Healthbars/support/fake_buff_extension.lua"),
		buff_templates = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua").templates,
	}, BossWorld)
	local env = t.Env.new({ settings = settings, game_modules = BossWorld.GAME_MODULES, sources = options.sources })

	-- Another mod's change function on the name pass (mark_mover = "foreign").
	world.foreign_mover = function()
		world.foreign_calls = world.foreign_calls + 1
	end

	-- The grudge marks' buffs (set_grudge_marks): no duration, no stacks, nothing Healthbars tracks.
	for _, mark in ipairs(BossWorld.GRUDGE_TEMPLATES) do
		world.buff_templates[mark.buff_name] = { name = mark.buff_name }
	end

	world.env, world.G = env, env.G
	install_ui_stand_ins(world, env)
	install_game(world, env)

	-- Healthbars first, so its hook_require runs when the element's file requires the definitions.
	local definitions_factory = env.modules[BossWorld.DEFINITIONS_PATH]

	env.modules[BossWorld.DEFINITIONS_PATH] = function(e)
		local definitions = definitions_factory(e)

		run_definitions_hooks(world, e, definitions, true)

		return definitions
	end

	local Settings, size_extra

	if options.size_extra == false then
		Settings = env.G.require(BossWorld.SETTINGS_PATH)
		size_extra, Settings.size_extra = Settings.size_extra, nil
	end

	if options.before_load then
		options.before_load(world)
	end

	world.mod = load_mod(world, env)

	if options.enabled then
		world.mod.on_enabled()
	end

	if Settings then
		Settings.size_extra = size_extra
	end

	if options.name_width then
		-- The core file's UIRenderer: the stand-in of support/game_modules.lua, loaded by its require,
		-- which every later load (a reload) gets again.
		local UIRenderer = env.loaded["scripts/managers/ui/ui_renderer"]

		assert(type(UIRenderer) == "table" and UIRenderer.draw_text, "boss_world: the marker file's renderer module")

		UIRenderer.styled_text_size = function(renderer, text, style)
			local measures = world.measures

			measures[#measures + 1] = { text = text, font_size = style.font_size, renderer = renderer }

			return options.name_width(text, style), style.font_size
		end
	end

	world.Base = env.G.require("scripts/ui/hud/elements/hud_element_base")
	world.Element = env.G.require(BossWorld.ELEMENT_PATH)
	world.definitions = env.G.require(BossWorld.DEFINITIONS_PATH)
	world.Settings = env.G.require(BossWorld.SETTINGS_PATH)
	install_hooks(world, env, world.mod)
	dispatch(world, "update")

	if options.lbm then
		assert(options.lbm == "before" or options.lbm == "after", "boss_world: lbm is \"before\" or \"after\"")

		local hooks = world.hooks.update
		local entry = { mod = { _name = "Literal Blight Marks", _enabled = true }, active = true, lbm = true,
			fn = function(self)
				lbm_update(world, self)
			end }
		local at = #hooks + 1

		if options.lbm == "before" then
			for i = 1, #hooks do
				if hooks[i].mod == world.mod then
					at = i

					break
				end
			end
		end

		table.insert(hooks, at, entry)
		world.lbm_hook = entry
	end

	-- The HUDs and their occupants, then the elements.
	world.hud = new_hud()

	if options.compass then
		world.compass = world:add_occupant(world.hud, BossWorld.COMPASS, { _show_compass = true })
	end

	if options.progress then
		world.progress = world:add_occupant(world.hud, BossWorld.PROGRESS, { _is_active = false })
	end

	world.element = world:new_element(world.hud)

	if options.spectator then
		world.spectator_hud = new_hud()

		if options.banner ~= false then
			world.banner = world:add_occupant(world.spectator_hud, BossWorld.BANNER, {})
		end

		world.spectator = world:new_element(world.spectator_hud)
		env.G.Managers.ui._spectator_hud = world.spectator_hud
	end

	world:hud_created()

	return world
end

-- A HUD's elements are made (option enabled; see the header).
function BossWorld:hud_created()
	if self.options.enabled then
		self.G.Managers.event:trigger("event_player_hud_created")
		install_hooks(self, self.env, self.mod)
	end
end

-- An occupant stand-in in `hud` (see the header): { __class_name = class_name, _parent = hud } with
-- `fields`, listed in the HUD's _elements and visible there unless `visible` is false.
function BossWorld:add_occupant(hud, class_name, fields, visible)
	local occupant = { __class_name = class_name, _parent = hud }

	for k, v in pairs(fields or {}) do
		occupant[k] = v
	end

	hud._elements[class_name] = occupant
	hud._currently_visible_elements[class_name] = visible ~= false

	return occupant
end

function BossWorld:set_compass(shown, visible)
	local compass = assert(self.compass, "boss_world: no compass stand-in (option compass)")

	compass._show_compass = shown
	compass._parent._currently_visible_elements[BossWorld.COMPASS] = visible ~= false
end

function BossWorld:set_progress(active)
	assert(self.progress, "boss_world: no progress bar stand-in (option progress)")._is_active = active
end

function BossWorld:set_banner_visible(visible)
	local hud = assert(self.spectator_hud, "boss_world: no spectator HUD (option spectator)")

	hud._currently_visible_elements[BossWorld.BANNER] = visible
end

function BossWorld:set_hud_scale(s)
	local render_settings = self.render_settings
	local scale = self.G.RESOLUTION_LOOKUP.scale * s

	self.hud_scale = s
	render_settings.scale, render_settings.inverse_scale = scale, 1 / scale
end

-- A new element, as UIHud creates it (ui_hud.lua:259: class:new(parent, draw_layer, start_scale)), in
-- `hud` (default the own HUD), listed and visible there, with the world's Recolor-like groups and bar
-- count.
function BossWorld:new_element(hud)
	hud = hud or self.hud

	local element = self.Element:new(hud, 0, self.render_settings.scale)
	local options = self.options

	hud._elements.HudElementBossHealth = element
	hud._currently_visible_elements.HudElementBossHealth = true
	self.element_mover[element] = self.definitions_mover
	self.pending_dt[element] = self.update_dt

	if options.recolor then
		self:add_recolor_groups(element, options.recolor.lines, options.recolor.columns)
	end

	if options.max_bars then
		element._max_health_bars = options.max_bars
	end

	return element
end

function BossWorld:add_recolor_groups(element, lines, columns)
	local definitions = self.definitions
	local groups = element._widget_groups

	for b = 2, lines * columns - 1 do
		local row, column = math.floor(b / columns), b % columns
		local left = column % 2 == 0
		local source = left and definitions.left_double_target_widget_definitions or
			definitions.right_double_target_widget_definitions
		local x = (left and -1 or 1) * RECOLOR_X * math.floor(column / 2)
		local group = {}

		for name, definition in pairs(source) do
			local widget = element:_create_widget(name .. "_recolor_" .. b, self.env.deep_clone(definition))

			widget.offset[1], widget.offset[2] = x, RECOLOR_Y * row
			group[name] = widget
		end

		groups[b + 2] = group
	end

	element._max_health_bars = lines * columns
end

-- A boss unit with its extensions (see the header). options: max_health (default 10000), health
-- (fraction, default 1), toughness (true: a toughness extension at full), depleted (true: its boss
-- extension says it starts depleted, so vanilla draws no Toughness bar), name (the unit's id),
-- expire and variant (the fake buff extension's options).
function BossWorld:add_boss(boss_breed, options)
	options = options or {}

	local index = #self.order + 1
	local unit = options.name or ("boss_" .. index)
	local max_health = options.max_health or 10000
	local health = { fraction = options.health or 1 }
	local fake = self.Fake.new({ templates = self.buff_templates, expire = options.expire, variant = options.variant,
		timing = options.timing })
	local extensions = {
		unit_data_system = {
			breed = function()
				return boss_breed
			end,
		},
		boss_system = {
			display_name = function()
				return boss_breed.display_name
			end,
			is_empowered = function()
				return false
			end,
			boss_is_depleted_interrupter = function()
				return options.depleted == true
			end,
		},
		health_system = {
			max_health = function()
				return max_health
			end,
			current_health_percent = function()
				return health.fraction
			end,
		},
		buff_system = fake,
		toughness_system = options.toughness and {
			current_toughness_percent = function()
				return 1
			end,
		} or nil,
	}

	self.max_health[boss_breed.name] = max_health
	self.env.units[unit] = extensions
	self.G.ALIVE[unit] = 1
	self.G.HEALTH_ALIVE[unit] = true
	self.units[unit] = { unit = unit, breed = boss_breed, fake = fake, health = health, extensions = extensions }
	self.order[index] = unit

	return unit, fake
end

-- The fake buff extension of a unit.
function BossWorld:fake(unit)
	return self.units[unit].fake
end

-- Adds `stacks` stacks of a buff template (fixtures/buff_templates.lua) to a unit.
function BossWorld:add_buff(unit, name, stacks)
	self.units[unit].fake:add(name, self.now, stacks or 1)
end

-- Gives a unit the first n of the world's grudge marks (GRUDGE_TEMPLATES, as buffs) and takes the
-- others away. The element counts them per bar in its next update, while the unit's health is alive
-- (hud_element_boss_health.lua:280-283, 584-624), into the target's num_grudge_marks.
function BossWorld:set_grudge_marks(unit, n)
	local fake = self.units[unit].fake

	for i, mark in ipairs(BossWorld.GRUDGE_TEMPLATES) do
		local name = mark.buff_name
		local held = fake:instance(name) ~= nil

		if i <= n and not held then
			fake:add(name, self.now, 1)
		elseif i > n and held then
			fake:remove(name)
		end
	end
end

function BossWorld:set_navigation_active(active)
	assert(self.navigation, "boss_world: no navigation handler (option compass)").active = active
end

-- The compass's update: _show_compass from the navigation handler, as _show_element decides it
-- (hud_element_player_compass.lua:303-314, 347).
function BossWorld:compass_update()
	local compass = assert(self.compass, "boss_world: no compass stand-in (option compass)")

	compass._show_compass = self.navigation == nil or self.navigation:is_active() == true
end

-- The own HUD made again (see the header): a new HUD, new occupants (the compass without
-- _show_compass, the progress bar as active as the old one), a new boss element, the encounters still
-- on started again.
function BossWorld:new_own_hud()
	local active = {}
	local old = self.element
	local progress_active = self.progress and self.progress._is_active == true

	for i = 1, #old._active_targets_array do
		active[old._active_targets_array[i].unit] = true
	end

	old:destroy(self.ui_renderer)

	self.hud = new_hud()

	if self.options.compass then
		self.compass = self:add_occupant(self.hud, BossWorld.COMPASS, {})
	end

	if self.options.progress then
		self.progress = self:add_occupant(self.hud, BossWorld.PROGRESS, { _is_active = progress_active })
	end

	self.element = self:new_element(self.hud)
	self:hud_created()

	for _, unit in ipairs(self.order) do
		if active[unit] then
			self:start(unit)
		end
	end
end

-- The boss extension's encounter start and end events (boss_extension.lua triggers them through
-- the event manager, which reaches every boss element).
function BossWorld:start(unit)
	self.G.Managers.event:trigger("boss_encounter_start", unit, self.units[unit].extensions.boss_system)
end

function BossWorld:finish(unit)
	self.G.Managers.event:trigger("boss_encounter_end", unit, self.units[unit].extensions.boss_system)
end

-- BossHealthFix's removal of a target without events (its normal hook on the element's update
-- removes it from the active array before vanilla's update): the element's own entries.
function BossWorld:prune(unit, element)
	element = element or self.element

	local array = element._active_targets_array

	for i = 1, #array do
		if array[i].unit == unit then
			table.remove(array, i)
			element._active_targets_by_unit[unit] = nil

			return true
		end
	end

	return false
end

-- A target table the element had, put back into its active array at `index` without events (as a
-- mod that pruned it could), keeping every table it already had.
function BossWorld:insert(target, index, element)
	element = element or self.element

	table.insert(element._active_targets_array, index, target)
	element._active_targets_by_unit[target.unit] = target
end

-- Healthbars' handler of an element method (its hook_safe), to call without the element's own
-- method and DMF's dispatch.
function BossWorld:handler(method)
	local hooks = self.hooks[method]

	for i = 1, #hooks do
		if hooks[i].mod == self.mod then
			return hooks[i].fn
		end
	end

	return nil
end

-- The status engine and the layout of the current load (the core file's get_status).
function BossWorld:status()
	return self.Core.get_status()
end

-- The unit dies (HEALTH_ALIVE cleared) or leaves the game (ALIVE cleared too).
-- What class.lua's delete leaves of an object (scripts/foundation/utilities/class.lua:5-11, 86-94):
-- __class_name and __deleted, and a metatable that raises on any other read. The world's
-- extensions hold their methods as fields, which the class holds in the game, so they go too.
local DESTROYED_META = {
	__index = function(object, key)
		error(string.format("Cannot access property %q on destroyed object of type %s", tostring(key),
			rawget(object, "__class_name") or "<unknown>"), 2)
	end,
}

local function delete_object(object, class_name)
	for key in pairs(object) do
		object[key] = nil
	end

	object.__class_name, object.__deleted = class_name, true
	setmetatable(object, DESTROYED_META)
end

-- A boss whose extensions go while a client still has its health alive, so its HUD target can outlive
-- them (a target that never ended: BossHealthFix's ghost). Its boss extension's destroy sends the end
-- event first (boss_extension.lua:101-102), in which vanilla starts the queue's first target, which
-- can be this boss itself (hud_element_boss_health.lua:219-224); then its boss, toughness and health
-- extensions are deleted (delete_object), and its health and unit are gone. Its unit data and the
-- stand-in buff extension stay reachable: the world updates that one every frame.
function BossWorld:remove_extensions(unit)
	local entry = self.units[unit]
	local extensions = entry.extensions

	self:finish(unit)

	for system, class_name in pairs({ boss_system = "BossExtension", toughness_system = "MinionToughnessExtension",
		health_system = "MinionHealthExtension" }) do
		if extensions[system] then
			delete_object(extensions[system], class_name)
		end
	end

	self.env.units[unit] = { unit_data_system = extensions.unit_data_system, buff_system = extensions.buff_system }
	self.G.HEALTH_ALIVE[unit] = nil
	self.G.ALIVE[unit] = nil
	entry.health.fraction = 0
end

function BossWorld:kill(unit)
	self.G.HEALTH_ALIVE[unit] = nil
	self.units[unit].health.fraction = 0
end

function BossWorld:despawn(unit)
	self.G.HEALTH_ALIVE[unit] = nil
	self.G.ALIVE[unit] = nil
end

-- The live elements: the HUD's and the spectator HUD's.
function BossWorld:elements()
	local list = { self.element }

	if self.spectator then
		list[2] = self.spectator
	end

	return list
end

-- One frame: the buff extensions update, then every element updates (unless throttled or hidden) and
-- draws (unless hidden), as UIHud does; the mark observer runs right before and after each draw.
-- Returns the widgets drawn this frame (in draw order). options.hidden: elements the HUD hides this
-- frame (no update, no draw).
function BossWorld:frame(dt, options)
	dt = dt or 1 / 60
	self.now = self.now + dt
	self.env.t = self.now
	self.frame_index = self.frame_index + 1

	local buff_time = self.options.buffs_on_gameplay_time and self.env:gameplay_time() or self.now

	for _, unit in ipairs(self.order) do
		self.units[unit].fake:update(buff_time)
	end

	local drawn = self.drawn

	for i = #drawn, 1, -1 do
		drawn[i] = nil
	end

	local hidden = options and options.hidden
	local throttle = self.options.throttle
	local bypass = throttle and self.throttle_bypass
	local due = not throttle or bypass or self.frame_index % throttle == 0
	local elements = self:elements()
	local pending_dt = self.pending_dt

	self.ui_renderer.dt = dt
	self.updated = due
	self.update_dt = due and 0 or self.update_dt + dt

	for i = 1, #elements do
		local element = elements[i]

		if not listed(hidden, element) then
			local pending = (pending_dt[element] or 0) + dt

			if due then
				pending_dt[element] = 0

				if throttle and self.throttle_bypass ~= nil then
					self:throttle_timer(element, bypass)
				end

				-- In UIThrottle's bypass the frame's own dt; the summed one is dropped.
				element:update(bypass and dt or pending, self.now, self.ui_renderer, self.render_settings, nil)
			else
				-- UIThrottle's frames between updates (UIThrottle.lua:245-251).
				pending_dt[element] = pending
				self.Base.update(element, dt, self.now, self.ui_renderer, self.render_settings, nil)
			end
		end
	end

	for i = 1, #elements do
		local element = elements[i]

		if not listed(hidden, element) then
			self:observe_marks(element, false)
			element:draw(dt, self.now, self.ui_renderer, self.render_settings, nil)
			self:observe_marks(element, true)
		end
	end

	return drawn
end

-- UIThrottle's bypass on or off from the next frame (see "Frames" in the header); needs the throttle
-- option.
function BossWorld:set_throttle_bypass(on)
	assert(self.options.throttle, "boss_world: set_throttle_bypass needs the throttle option")
	self.throttle_bypass = on and true or false
end

-- UIThrottle's timer on an element, as its update finds it (UIThrottle.lua:62-69, 232-247): made at
-- the first call; fps false and nothing summed in a bypass update, the rate in a due update.
function BossWorld:throttle_timer(element, bypass)
	local timer = rawget(element, "_ui_throttle_timer")

	if timer == nil then
		timer = { debt = 0, elapsed = 0, phase = 0, fps = false }
		element._ui_throttle_timer = timer
	end

	if bypass then
		timer.fps, timer.elapsed = false, 0
	else
		timer.fps, timer.elapsed = 60 / self.options.throttle, 0
	end

	return timer
end

function BossWorld:frames(count, dt, options)
	for _ = 1, count do
		self:frame(dt, options)
	end
end

-- The world's record of an element's update, after its hooks (the dispatch calls it): the time, the
-- update's dt and whether the element was active, and for an active update the top_mode snapshot.
function BossWorld:after_update(element, dt)
	local info = self.update_info[element]

	if not info then
		info = { count = 0 }
		self.update_info[element] = info
	end

	local timer = rawget(element, "_ui_throttle_timer")

	info.t, info.dt, info.active, info.count = self.now, dt, element._is_active ~= false, info.count + 1
	info.reset = type(timer) == "table" and timer.fps == false
	self.updated_at[element] = self.now

	if info.active then
		-- Protected: a widget a test planted to raise must not fail the frame here. An oracle that
		-- raised answers top_mode with the reason "oracle_error: <message>".
		local ok, state = pcall(self.top_state_now, self, element)

		self.top_snapshot[element] = ok and state or { t = self.now, error = tostring(state), modes = {} }
	end
end

-- HudElementBase.update wrapped as a normal hook (HUDTweaker's pattern): fn(element, dt, t,
-- ui_renderer, render_settings, input_service) runs before the base update, on every call (inside the
-- boss element's update, :385, and on the throttle's frames between updates). Returns the remover.
function BossWorld:base_update_hook(fn)
	local Base = self.Base
	local original = Base.update
	local wrapper = function(element, ...)
		fn(element, ...)

		return original(element, ...)
	end

	Base.update = wrapper

	return function()
		if Base.update == wrapper then
			Base.update = original
		end
	end
end

-- The scenegraph node `id` of an element (nil without one), and its centre y and x (see the header).
function BossWorld:node(element, id)
	local scenegraph = (element or self.element)._ui_scenegraph

	return scenegraph and rawget(scenegraph, id) or nil
end

function BossWorld:node_center(element, id)
	local node = assert(self:node(element, id), "boss_world: no scenegraph node " .. tostring(id))
	local position, size = node.world_position, node.size

	return position[2] + size[2] * 0.5, position[1] + size[1] * 0.5
end

-- Healthbars' persistent "boss_marks" table (nil before it made one) and its mover.
function BossWorld:boss_marks()
	local store = self.env.persistent.Healthbars

	return store and store.boss_marks or nil
end

function BossWorld:mover()
	local marks = self:boss_marks()

	return marks and marks.move or nil
end

-- A mover that raises in place of Healthbars' (see the header); returns it.
function BossWorld:plant_thrower(message)
	local marks = self.mod:persistent_table("boss_marks")
	local world = self
	local function thrower()
		if world.mover_failed_at == nil then
			world.mover_failed_at = world.now
		end

		error(message or "boss_world: a planted mover error", 0)
	end

	marks.move = thrower

	return thrower
end

function BossWorld:note_mover_failure()
	if self.mover_failed_at == nil then
		self.mover_failed_at = self.now
	end
end

-- The mark_mover mode from now on (true, false or "foreign"; see the header). Elements made later
-- follow it; "foreign" and false change the loaded definitions at once.
function BossWorld:set_mark_mover(mode)
	local definitions = self.definitions

	if mode == false then
		self.mover_mode = "none"
		remove_movers(self, definitions)
		self.definitions_mover = "none"
	elseif mode == "foreign" then
		self.mover_mode = "foreign"
		plant_foreign_movers(self, definitions)
		self.definitions_mover = "foreign"
	else
		self.mover_mode = "ok"

		if self.foreign_planted then
			for _, health in ipairs(health_definitions(definitions)) do
				local pass = name_pass(health)

				if pass and pass.change_function == self.foreign_mover then
					pass.change_function = nil
				end
			end

			self.foreign_planted = false
			self.definitions_mover = "none"
		end
	end
end

-- A foreign name offset y on a group's health widget (see the header). Returns the health widget.
function BossWorld:plant_name_y(element, group_index, y)
	element = element or self.element

	local health = element._widget_groups[group_index].health

	if y ~= nil then
		health.style.text.offset[2] = y
	end

	self.planted_names[health] = y ~= NAME_Y and y or nil

	return health
end

function BossWorld:planted_name_y(element, group_index)
	local group = (element or self.element)._widget_groups[group_index]

	return group and group.health and self.planted_names[group.health] or nil
end

-- Whether the boss indicators are shown and which kinds are on, from the settings (see top_mode).
function BossWorld:boss_kinds()
	local mod, settings = self.mod, self.env.settings
	local shown = mod._enabled ~= false and settings.show_vanilla_boss_bar_indicators == true and
		not mod._inactive_outside_psykhanium and not mod._psykhanium_vanilla_only
	local full = mod._psykhanium_full_debug_display == true
	local registry = self:status().DEFAULT_REGISTRY
	local dots, debuffs = false, false

	for i = 1, #registry do
		local entry = registry[i]

		if full or settings[entry.toggle] == true then
			if entry.category == "dot" then
				dots = true
			else
				debuffs = true
			end
		end
	end

	return shown and true or false, dots, debuffs
end

-- One group's eligibility for the classic layout (see the header), given the element's state.
function BossWorld:group_mode(element, state, index, target)
	local group = element._widget_groups[index]
	local health = group and group.health

	if not health then
		return { under = false, reason = "not_drawn", top = false }
	end

	if not (state.active and state.shown and (state.dots or state.debuffs)) then
		return { under = false, reason = "off", top = false }
	end

	-- The node first: an on-demand group's offset is not read (a test plants one that raises).
	if health.scenegraph_id ~= "health_bar" or not health.offset or health.offset[2] ~= 0 then
		return { under = false, reason = "not_top", top = false }
	end

	local widget = self:indicator(group)
	local widget_offset = widget and widget.offset

	if not widget or widget.content.healthbars_dynamic == true or widget.scenegraph_id ~= "health_bar" or
		not widget_offset or widget_offset[2] ~= 0 then
		return { under = false, reason = "indicator", top = true }
	end

	if state.lower then
		return { under = false, reason = "lower_line", top = true }
	end

	if self.planted_names[health] ~= nil then
		return { under = false, reason = "foreign_name", top = true }
	end

	local mover = self.element_mover[element] or "ok"

	if mover ~= "ok" then
		return { under = false, reason = mover == "foreign" and "foreign_mover" or "no_mover", top = true }
	end

	if self.mover_failed_at ~= nil then
		return { under = false, reason = "mover_failed", top = true }
	end

	-- The lift where vanilla draws a Toughness bar (hud_element_boss_health.lua:324-328): a toughness
	-- extension, and a boss extension that does not start depleted; none on a boss extension that is
	-- gone (remove_extensions: the bar of a target that never ended).
	local unit = target and self.units[target.unit]
	local extensions = unit and unit.extensions
	local boss = extensions and extensions.boss_system
	local lift = extensions ~= nil and extensions.toughness_system ~= nil and boss ~= nil and
		not rawget(boss, "__deleted") and not boss.boss_is_depleted_interrupter()

	return { under = true, key = lift and "lift" or false, top = true }
end

-- The eligibility of every bar's group of an element, now (see the header).
function BossWorld:top_state_now(element)
	element = element or self.element

	local shown, dots, debuffs = self:boss_kinds()
	local targets = element._active_targets_array
	local n = #targets
	local num_bars = math.min(n, element._max_health_bars or 2)
	local groups = element._widget_groups
	local lower = false

	-- A lower line: Healthbars.lua's rule, on the groups of bars 3 and up (Recolor's lines,
	-- RecolorBossHealthBars.lua:292-374; Literal Blight Marks' second row, :16, 242-249, 433).
	for i = 3, num_bars do
		local group = groups[i + 1]
		local health = group and group.health

		if health and health.scenegraph_id == "health_bar" then
			local y = health.offset and health.offset[2]

			if type(y) == "number" and y > 0 then
				lower = true

				break
			end
		end
	end

	local state = {
		t = self.now,
		active = element._is_active ~= false,
		shown = shown,
		dots = dots,
		debuffs = debuffs,
		rows = dots and debuffs and 2 or (dots or debuffs) and 1 or 0,
		num_bars = num_bars,
		lower = lower,
		modes = {},
	}

	for i = 1, num_bars do
		local index = n > 1 and i + 1 or i

		state.modes[index] = self:group_mode(element, state, index, targets[i])
	end

	return state
end

function BossWorld:top_state(element)
	return self.top_snapshot[element or self.element]
end

local function mode_values(state, index)
	if not state then
		return false, nil, "no_update", false
	end

	if state.error then
		return false, nil, "oracle_error: " .. state.error, false
	end

	local mode = state.modes[index]

	if not mode then
		return false, nil, "not_drawn", false
	end

	return mode.under, mode.key, mode.reason, mode.top
end

function BossWorld:top_mode(element, group_index)
	return mode_values(self.top_snapshot[element or self.element], group_index)
end

function BossWorld:top_mode_now(element, group_index)
	return mode_values(self:top_state_now(element), group_index)
end

-- The mark observer (see the header): before the draw (after = false) a changed y becomes the base;
-- after it (after = true) the y is kept as the post-draw value.
function BossWorld:observe_marks(element, after)
	local observed = self.mark_observer

	for _, group in pairs(element._widget_groups) do
		local health = group.health
		local style = health and health.style

		if style and style.grudge_mark_1 then
			local marks = observed[health]

			if not marks then
				local definition = self.definition_of[health]
				local defined = definition and definition.style

				marks = {}
				observed[health] = marks

				for i = 1, #MARK_STYLE_IDS do
					local id = MARK_STYLE_IDS[i]
					local entry = style[id]

					if entry and entry.offset then
						local from = defined and defined[id]
						local y = from and from.offset and from.offset[2]

						if y == nil then
							y = entry.offset[2]
						end

						marks[id] = { base = y, post_draw = y }
					end
				end
			end

			for id, mark in pairs(marks) do
				local entry = style[id]
				local y = entry and entry.offset and entry.offset[2]

				if after then
					mark.post_draw = y
				elseif y ~= mark.post_draw then
					mark.base = y
				end
			end
		end
	end
end

function BossWorld:mark_base(element, group_index, style_id)
	local group = (element or self.element)._widget_groups[group_index]
	local marks = group and group.health and self.mark_observer[group.health]
	local mark = marks and marks[style_id]

	if not mark then
		return nil
	end

	return mark.base, mark.post_draw
end

-- Vanilla's anchor event, as another caller sends it (event_manager.lua:60-66 calls the method by
-- name on every element registered for it): the on-demand bars laid out again.
function BossWorld:update_anchors(value)
	self.G.Managers.event:trigger("event_boss_hud_update_dynamic_bar_anchors", value)
end

-- The mapping of the element's update and draw (hud_element_boss_health.lua:266-273, 391-398): bar
-- i shows target i in group (n > 1 and i + 1 or i). Returns { { index =, group =, target = } }.
function BossWorld:mapping(element)
	element = element or self.element

	local targets = element._active_targets_array
	local n = #targets
	local list = {}

	for i = 1, math.min(n, element._max_health_bars) do
		local index = n > 1 and i + 1 or i

		list[i] = { index = index, group = element._widget_groups[index], target = targets[i] }
	end

	return list
end

-- A group's Healthbars indicator widget: in the group while it shows something, otherwise parked
-- in the mod's persistent table (Healthbars.lua's parked_boss_indicators, the same table across
-- reloads); nil without one.
function BossWorld:indicator(group)
	local parked = rawget(self.mod, "_boss_parked_indicators")

	return group.healthbars_indicators or (parked ~= nil and parked[group] or nil)
end

-- Takes a group's indicator widget away, from the group and from the parked ones, and returns it.
function BossWorld:remove_indicator(group)
	local widget = self:indicator(group)
	local parked = rawget(self.mod, "_boss_parked_indicators")

	group.healthbars_indicators = nil

	if parked then
		parked[group] = nil
	end

	return widget
end

-- The group (index) a drawn widget belongs to, of the element; nil for none.
function BossWorld:group_of(widget, element)
	element = element or self.element

	for index, group in pairs(element._widget_groups) do
		for _, w in pairs(group) do
			if w == widget then
				return index
			end
		end
	end

	return nil
end

-- Whether the widget was drawn in the last frame.
function BossWorld:was_drawn(widget)
	for i = 1, #self.drawn do
		if self.drawn[i] == widget then
			return true
		end
	end

	return false
end

-- The indexes of the passes of a widget that draw: the widget visible, then per pass content and
-- style not hidden and its visibility function true (ui_widget.lua:419-446).
function BossWorld.drawn_passes(widget)
	local list = {}

	if not widget.visible then
		return list
	end

	local content, style = widget.content, widget.style

	for i, pass in ipairs(widget.passes) do
		local pass_content = pass.content_id and content[pass.content_id] or content
		local style_data = pass.style_id and style[pass.style_id] or style
		local visible = content.visible ~= false and pass_content.visible ~= false and style_data.visible ~= false

		if visible and pass.visibility_function then
			visible = pass.visibility_function(pass_content, style_data)
		end

		if visible then
			list[#list + 1] = i
		end
	end

	return list
end

-- The row key a top bar's indicator widget is written with, from vanilla's data and the name_width
-- option alone (HealthbarsCore.lua's boss_name_left): false without the option, without a name, on
-- another node than its health widget's, with the name elsewhere than 48 above the widget's centre,
-- or when the width is no number from 0 to under 640 (the name box's width, where it wraps); else
-- the name's left edge in the widget's frame, and the width. The option is called directly
-- (protected), so world.measures holds only the mod's calls.
function BossWorld:name_left(group, widget, target)
	local name_width = self.options.name_width
	local health = group.health
	local style = health and health.style and health.style.text
	local text = target.localized_display_name

	if not name_width or not style or text == nil or health.scenegraph_id ~= widget.scenegraph_id then
		return false
	end

	local name_offset, bar_offset, offset = style.offset, health.offset, widget.offset

	if (bar_offset[2] - offset[2]) + name_offset[2] ~= -48 then
		return false
	end

	local ok, width = pcall(name_width, text, style)

	if not ok or type(width) ~= "number" or not (width >= 0 and width < 640) then
		return false
	end

	local left = (bar_offset[1] - offset[1]) + name_offset[1] - width * 0.5

	if left ~= left then
		return false
	end

	return left, width
end

-- What a fresh write of `state` gives for a widget built from `definition`: a new widget from the
-- definition, written by the current load's Layout.apply_boss (template.get_status of the core
-- file it loaded) with a copy of the state, so the state's own records are not touched; visible as
-- the writer sets it. `row` is the row key; extra arguments go to apply_boss. The write counts in the
-- layout's boss_writes (count around a frame, not around a check). Returns the widget and what
-- apply_boss returned (the placed indicators).
function BossWorld:fresh_write(definition, state, row, ...)
	local UIWidget = self.G.require("scripts/managers/ui/ui_widget")
	local _, Layout = self.Core.get_status()
	local widget = UIWidget.init("fresh", definition)
	local placed = Layout.apply_boss(widget, self.env.deep_clone(state), row, ...)

	widget.visible = placed ~= false and placed > 0

	return widget, placed
end

-- Settings: a setting changes as DMF changes it (mod:set, then on_setting_changed).
function BossWorld:set(setting_id, value)
	self.env.settings[setting_id] = value
	self.mod.on_setting_changed(setting_id)
	install_hooks(self, self.env, self.mod)
end

-- DMF disables the mod's hooks, then calls on_disabled (toggling.lua:19-21); enabling calls
-- on_enabled with the hooks back on.
function BossWorld:disable()
	self.mod._enabled = false
	self.mod.on_disabled()
end

function BossWorld:enable()
	self.mod._enabled = true

	for _, hooks in pairs(self.hooks) do
		for i = 1, #hooks do
			if hooks[i].mod == self.mod then
				hooks[i].active = true
			end
		end
	end

	self.mod.on_enabled()
	install_hooks(self, self.env, self.mod)
end

-- A mod reload: the old load's on_unload(false) tears down, its hooks go, and Healthbars.lua runs
-- again with a new mod object; its hook_require runs at once on the loaded definitions (with the
-- mark_mover mode around it), and its hooks are installed after every hook already there (the
-- Literal Blight Marks stand-in's stays where it was). The elements and their widgets stay; a mover
-- failure stamped before is cleared (the new load starts without one).
function BossWorld:reload()
	local env = self.env
	local old = self.mod

	old.on_unload(false)

	for _, hooks in pairs(self.hooks) do
		for i = #hooks, 1, -1 do
			if hooks[i].mod == old then
				table.remove(hooks, i)
			end
		end
	end

	old._enabled = false
	env.mods.Healthbars = nil
	env.mod = env:add_mod("Healthbars")
	self.mod = load_mod(self, env)
	self.mover_failed_at = nil
	run_definitions_hooks(self, env, self.definitions, false)

	if self.options.enabled then
		self.mod.on_enabled()
	end

	install_hooks(self, env, self.mod)
end

-- A HUD rebuild: the element (and the spectator's) is destroyed and a new one made in the same HUD,
-- and every encounter that is still on is started again for it, as the boss extensions do for a new
-- boss element (boss_extension.lua re-sends its start).
function BossWorld:rebuild()
	local active = {}

	for _, element in ipairs(self:elements()) do
		for i = 1, #element._active_targets_array do
			active[element._active_targets_array[i].unit] = true
		end

		element:destroy(self.ui_renderer)
	end

	self.element = self:new_element(self.hud)

	if self.spectator then
		self.spectator = self:new_element(self.spectator_hud)
	end

	self:hud_created()

	for _, unit in ipairs(self.order) do
		if active[unit] then
			self:start(unit)
		end
	end
end

-- Destroys the spectator HUD's element and drops the spectator HUD (Managers.ui._spectator_hud) with
-- its occupants: the world keeps nothing of it.
function BossWorld:destroy_spectator()
	self.spectator:destroy(self.ui_renderer)
	self.spectator, self.spectator_hud, self.banner = nil, nil, nil
	self.G.Managers.ui._spectator_hud = nil
end

return BossWorld
