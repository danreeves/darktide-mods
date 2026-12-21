-- Scenarios for the status indicator parity pair (support/status_parity.lua). Each is
-- { name, group, options, frames, dt, events = { [frame] = { event, ... } } }; the events are
-- Pair:apply's.
--
-- Groups:
--   A  every indicator in every display mode (each dropdown option, a value outside the dropdown and
--      none), with DoT numbers only on and off, both font sizes at 10 and 24, the info label row and
--      the five Warpfire tints; each run ramps its buffs past their caps, steps the progress from 1
--      to 0.5 to 0, and removes them stack by stack; then Time (s) of the timer model (increment 14):
--      windows lengthened by add_duration_of_stacking_buff, drains of a burning owner, and the Mortis
--      grenade's Brittleness, without a duration, alone; then the display values added since (Time (s)
--      of Bleed, Burn and Toxin, Warpfire's display)
--   B  combinations: everything at once (a ninth debuff dropped), DoTs only, debuffs only and the
--      row swap, Electrocuted from a constant keyword, a conditional one and a keyword one frame
--      late, the keyword's buff changing (also while both categories are off), Sanctification with
--      and without Burn, Increased damage taken at its colour steps, at 26.4999...% and at a value
--      whose addition order shows, with each source increment 7 corrected or added, the Icon of
--      Purity's two tiers through its template context, the Hive Scum passives' Brittleness, and a
--      swap between two damage taken values that print the same, inside a categories off/on cycle
--      and before a death; with the game's buff timing (ticks that drift, stacks that drain),
--      Sanctification paused by its infinite-duration keyword, and drains in Time (s) refreshed
--      mid-drain at uneven frame times, Bleed, Burn (paused, of a burning owner), Warpfire and Toxin
--      among them
--   C  settings timing: a mode switch between polls, a toggle off mid-effect, per-enemy categories
--      off and on with steady values, a full-debug flip without a settings revision, every toggle
--      off and the categories on again with a stale signature, a settings reset (every setting back
--      to its default in one frame, in a fixed order, then on_settings_reset's revision) and a
--      slider storm (a revision every frame)
--   D  lifecycle: deaths with effects at post-kill 0, 1 and 5 s with and without the DPS report, a
--      marker created over existing effects, a unit without a buff extension, damage and shield
--      changes during effects
--   E  breeds: Brittleness on armoured and Infested enemies, Weapon Malfunction on listed and
--      unlisted ones
--   F  Stagger: the host's end time, the blackboard, Animation Events' estimate, and the setting off
--      under full debug
--   G  boss bars: the setting off and on, a non-boss breed, a dead unit, no buff extension, a target
--      moved to another widget, a moved bar, three bars, a state from an older load, widgets without
--      styles
--   H  boss targets of their own (boss_units): two to six targets with different effects trading the
--      boss bars of Darktide 1.14 (the single bar, the two double bars, a Recolor-like lower row and
--      228-wide bars at the on-demand bars' offsets): swaps every 20 frames, an end that shifts the
--      later targets down, 2 -> 1 -> 2 bars, a hide while the target shows elsewhere and comes back
--      changed, a settings change while a target is on no widget, a Time (s) countdown, moved bars,
--      stacks that change while the target shows on another widget and then come back, and settings
--      and the full-debug flag changed while the boss bars resolve the settings themselves (no
--      marker)
--   R  seeded random runs (Scenarios.fuzz)

local Scenarios = {}

local Parity -- support/status_parity.lua, set by Scenarios.load
local UNSET

-- The Icon of Purity's buff on monsters and captains. The fixture's stand-in for its switch picks the
-- x1.30 table while the template context's source_unit is "banner_near" (the game: the banner within
-- 10 m), x1.15 otherwise.
local BANNER = "dauntless_ability_banner_vs_monsters_damage_taken_multiplier"
local NEAR = { "context", BANNER, "source_unit", "banner_near" }

-- The indicators of ddf28d8 with the buffs that show them, in the order of its DEBUFF_DEFS, then the
-- ones added since (appended, as group A's settings combinations rotate with a running index).
-- `mode` is the display setting and `outside` a value outside its dropdown. Warpfire's is its display
-- (increment 14); group A still walks its five tints, its frozen values (FROZEN_MODES).
local INDICATORS = {
	{ id = "stagger", toggle = "stagger", mode = "stagger_display", stagger = true },
	{ id = "bleed", toggle = "bleed", mode = "bleed_display", templates = { "bleed" } },
	-- "icon_only" is outside Chordclaw Bleed's dropdown, and only a display rule that reads it
	-- would keep its icon with DoT numbers only.
	{ id = "chordclaw_bleed", toggle = "chordclaw_bleed", mode = "chordclaw_bleed_display", outside = "icon_only",
		templates = { "bleed_long" } },
	{ id = "burn", toggle = "burn", mode = "burn_display", templates = { "flamer_assault", "holy" } },
	{ id = "phosphor_burn", toggle = "phosphor_burn", mode = "phosphor_burn_display", templates = { "phosphor_burn" } },
	{ id = "warpfire", toggle = "warpfire", mode = "warpfire_display", templates = { "warp_fire" } },
	{ id = "toxin", toggle = "toxin", mode = "toxin_display",
		templates = { "neurotoxin_interval_buff", "neurotoxin_interval_buff2", "neurotoxin_interval_buff3",
			"exploding_toxin_interval_buff", "saw_rending_debuff" } },
	{ id = "electrocuted", toggle = "electrocuted",
		templates = { "shock_effect", "psyker_protectorate_spread_chain_lightning_interval",
			"cryptic_overload_keystone_increase_damage_taken_debuff", "adamant_whistle_electrocution" } },
	{ id = "weapon_malfunction", toggle = "weapon_malfunction", breed = "gunner",
		templates = { "minion_weapon_malfunction" } },
	{ id = "brittleness", toggle = "brittleness_indicator", mode = "brittleness_indicator_display",
		templates = { "rending_debuff", "rending_debuff_medium", "rending_burn_debuff", "phosphor_rending_debuff",
			"shotgun_special_rending_debuff", "saw_rending_debuff",
			"hordes_buff_grenade_explosion_applies_rending_debuff_effect",
			"broker_passive_ranged_apply_brittleness_stack", "broker_passive_melee_apply_brittleness_stack" } },
	{ id = "skullcrusher", toggle = "skullcrusher", mode = "skullcrusher_display",
		templates = { "increase_damage_received_while_staggered" } },
	{ id = "thunderstrike", toggle = "thunderstrike", mode = "thunderstrike_display",
		templates = { "increase_impact_received_while_staggered" } },
	{ id = "melee_damage_taken", toggle = "melee_damage_taken", mode = "melee_damage_taken_display",
		templates = { "ogryn_staggering_damage_taken_increase", "adamant_staggering_enemies_take_more_damage" } },
	{ id = "damage_taken", toggle = "damage_taken", mode = "damage_taken_display",
		templates = { "ogryn_recieve_damage_taken_increase_debuff", "increase_damage_taken",
			"broker_passive_toxin_infected_enemies_take_increased_damage_debuff",
			"hordes_buff_broker_flash_grenade_increase_damage_taken_effect", "cryptic_servo_skull_debuff",
			"hordes_buff_increase_next_hit_damage", "ogryn_taunt_increased_damage_taken_buff", "adamant_drone_enemy_debuff",
			"psyker_discharge_damage_debuff",
			"zealot_bled_enemies_take_more_damage_effect", "cryptic_overload_keystone_increase_damage_taken_debuff",
			"veteran_improved_tag_debuff", "psyker_protectorate_spread_chain_lightning_interval_improved",
			"psyker_protectorate_spread_charged_chain_lightning_interval_improved",
			"psyker_heavy_swings_shock_improved", "adamant_whistle_electrocution", BANNER } },
	{ id = "empyric_shock", toggle = "empyric_shock", mode = "empyric_shock_display",
		templates = { "psyker_force_staff_quick_attack_debuff" } },
	-- Increment 13 (the oracle has it through its corrections, support/oracle_corrections.lua).
	{ id = "sanctification", toggle = "sanctification", mode = "sanctification_display", outside = "percent",
		templates = { "holy" } },
}

Scenarios.INDICATORS = INDICATORS

local TOGGLES = {}
local MODE_SETTINGS = {}

for i = 1, #INDICATORS do
	TOGGLES[#TOGGLES + 1] = INDICATORS[i].toggle

	if INDICATORS[i].mode then
		MODE_SETTINGS[#MODE_SETTINGS + 1] = INDICATORS[i].mode
	end
end

Scenarios.TOGGLES = TOGGLES

-- The indicators the seeded runs (Scenarios.fuzz) draw a toggle and a display setting from: the 15
-- that INDICATORS listed before increment 13, by id in its order. A draw is an index into these
-- lists, so they stay frozen: an indicator added to INDICATORS later changes no seed's draws, and
-- its own events in the fuzz need a generator of their own. Groups A and C still walk every
-- indicator.
local FUZZ_IDS = { "stagger", "bleed", "chordclaw_bleed", "burn", "phosphor_burn", "warpfire", "toxin", "electrocuted",
	"weapon_malfunction", "brittleness", "skullcrusher", "thunderstrike", "melee_damage_taken", "damage_taken",
	"empyric_shock" }
local FUZZ_INDICATORS = {}
local FUZZ_TOGGLES = {}

for i = 1, #FUZZ_IDS do
	for k = 1, #INDICATORS do
		if INDICATORS[k].id == FUZZ_IDS[i] then
			FUZZ_INDICATORS[i] = INDICATORS[k]
		end
	end

	assert(FUZZ_INDICATORS[i], "no indicator " .. FUZZ_IDS[i])
	FUZZ_TOGGLES[i] = FUZZ_INDICATORS[i].toggle
end

-- The display values the seeded runs draw and group A walks, frozen at db47550's dropdowns: per
-- indicator id, its display setting and that dropdown's values, then the value outside it (the
-- indicator's `outside`, else "not_an_option"); frozen_values appends none (UNSET). A draw is an
-- index into a list and group A's running index picks each run's settings combination, so the
-- live dropdowns would change every seed's draws and every later run when an option is added, and
-- an indicator's `mode` naming another setting (Warpfire's is its colour) would swap a whole list.
-- These are read by id, never through `mode`. A value added to a dropdown since, or a display
-- setting an indicator gained, gets group A runs appended after these (Scenarios.group_a), and its
-- seeded draws need a generator of their own, apart from the Sanctification draws' (fuzz).
local FROZEN_MODES = {
	{ "stagger", "stagger_display", { "icon_only", "time", "not_an_option" } },
	{ "bleed", "bleed_display", { "stacks", "icon_only", "not_an_option" } },
	{ "chordclaw_bleed", "chordclaw_bleed_display", { "stacks", "time", "icon_only" } },
	{ "burn", "burn_display", { "stacks", "icon_only", "not_an_option" } },
	{ "phosphor_burn", "phosphor_burn_display", { "icon_only", "time", "not_an_option" } },
	{ "warpfire", "warpfire_color_option", { "warpfire_color_option_one", "warpfire_color_option_two",
		"warpfire_color_option_three", "warpfire_color_option_four", "warpfire_color_option_five", "not_an_option" } },
	{ "toxin", "toxin_display", { "stacks", "icon_only", "not_an_option" } },
	{ "brittleness", "brittleness_indicator_display", { "stacks", "icon_text", "icon_only", "time", "not_an_option" } },
	{ "skullcrusher", "skullcrusher_display", { "stacks", "percent", "icon_only", "time", "not_an_option" } },
	{ "thunderstrike", "thunderstrike_display", { "stacks", "percent", "icon_only", "time", "not_an_option" } },
	{ "melee_damage_taken", "melee_damage_taken_display", { "icon_text", "icon_only", "not_an_option" } },
	{ "damage_taken", "damage_taken_display", { "icon_text", "icon_only", "not_an_option" } },
	{ "empyric_shock", "empyric_shock_display", { "stacks", "percent", "time", "not_an_option" } },
	{ "sanctification", "sanctification_display", { "stacks", "time", "icon_only", "percent" } },
}

-- The display values increment 14 added (#159): Time (s) of Bleed, Burn and Toxin, and Warpfire's
-- display setting, with a value outside each dropdown, frozen as FROZEN_MODES are. The seeded runs
-- draw them from a generator of their own (fuzz), so no seed's other draws move.
local ADDED_MODES = {
	{ "bleed", "bleed_display", { "stacks", "icon_only", "time", "not_an_option" } },
	{ "burn", "burn_display", { "stacks", "icon_only", "time", "not_an_option" } },
	{ "warpfire", "warpfire_display", { "stacks", "time", "not_an_option" } },
	{ "toxin", "toxin_display", { "stacks", "icon_only", "time", "not_an_option" } },
}

-- Indicator id -> its FROZEN_MODES entry.
local FROZEN_BY_ID = {}

for i = 1, #FROZEN_MODES do
	FROZEN_BY_ID[FROZEN_MODES[i][1]] = FROZEN_MODES[i]
end

-- The settings a status scenario changes, in a fixed order (the reset walks them in it).
local STATUS_SETTINGS = { "dot_numbers_only", "dot_text_font_size", "debuff_text_font_size",
	"show_vanilla_boss_bar_indicators" }

for i = 1, #TOGGLES do
	STATUS_SETTINGS[#STATUS_SETTINGS + 1] = TOGGLES[i]
end

for i = 1, #MODE_SETTINGS do
	STATUS_SETTINGS[#STATUS_SETTINGS + 1] = MODE_SETTINGS[i]
end

-- Sanctification's colour, which is not its mode.
STATUS_SETTINGS[#STATUS_SETTINGS + 1] = "sanctification_color_option"

-- And every frozen display setting no indicator's `mode` names any more (Warpfire's colour, since
-- its `mode` became its display in increment 14), so the reset keeps walking it.
for i = 1, #FROZEN_MODES do
	local setting = FROZEN_MODES[i][2]
	local listed = false

	for k = 1, #STATUS_SETTINGS do
		listed = listed or STATUS_SETTINGS[k] == setting
	end

	if not listed then
		STATUS_SETTINGS[#STATUS_SETTINGS + 1] = setting
	end
end

table.sort(STATUS_SETTINGS)

local function new_events()
	local events = {}

	local function at(frame, event)
		local list = events[frame]

		if not list then
			list = {}
			events[frame] = list
		end

		list[#list + 1] = event
	end

	return events, at
end

local DESCRIPTIONS

-- The dropdown values of a setting from the mod's options, plus a value outside them and none.
local function mode_values(t, setting_id, outside)
	if not DESCRIPTIONS then
		local Settings = dofile(t.root .. "tests/Healthbars/support/settings.lua")

		DESCRIPTIONS = Settings.describe(Settings.load(t.Env))
	end

	local values

	for _, d in ipairs(DESCRIPTIONS) do
		if d.id == setting_id then
			values = {}

			for i = 1, #d.options do
				values[i] = d.options[i]
			end
		end
	end

	assert(values, "no dropdown " .. setting_id)
	values[#values + 1] = outside or "not_an_option"
	values[#values + 1] = UNSET

	return values
end

-- A FROZEN_MODES entry's values and none (UNSET), as mode_values gave them at db47550.
local function frozen_values(entry)
	local values = {}

	for i = 1, #entry[3] do
		values[i] = entry[3][i]
	end

	values[#values + 1] = UNSET

	return values
end

-- The number of applications that takes a template past its stacking limit: two more than its cap
-- (or max_stacks), so a template without a cap counts past the indicator's own cap.
local function overflow(fixture, name)
	local template = fixture.templates[name]

	return (template.max_stacks_cap or template.max_stacks or 1) + 2
end

-- A ramp of all `templates` together, one application each every `step` frames, from `frame`.
-- Returns the next free frame.
local function ramp(at, fixture, templates, frame, step)
	local top = 0

	for i = 1, #templates do
		top = math.max(top, overflow(fixture, templates[i]))
	end

	for n = 1, top do
		for i = 1, #templates do
			if n <= overflow(fixture, templates[i]) then
				at(frame, { "add", templates[i] })
			end
		end

		frame = frame + step
	end

	return frame, top
end

local function drain(at, templates, top, frame, step)
	for _ = 1, top do
		for i = 1, #templates do
			at(frame, { "remove", templates[i] })
		end

		frame = frame + step
	end

	return frame
end

local COMBOS = {
	{ numbers_only = false, dot_font = 14, debuff_font = 14, info = false },
	{ numbers_only = true, dot_font = 10, debuff_font = 10, info = true },
	{ numbers_only = false, dot_font = 24, debuff_font = 24, info = true },
	{ numbers_only = true, dot_font = 14, debuff_font = 24, info = false },
}

-- Group A: one run of `indicator` with its display setting `setting` (nil for none) at `value`, in
-- the settings combination `combo`.
local function indicator_run(fixture, indicator, setting, value, combo, boss)
	local events, at = new_events()
	local settings = {
		dot_numbers_only = combo.numbers_only,
		dot_text_font_size = combo.dot_font,
		debuff_text_font_size = combo.debuff_font,
		stagger = indicator.stagger or nil,
	}

	if setting then
		settings[setting] = value
	end

	local frame, top = 2, 0

	if indicator.stagger then
		at(frame, { "stagger", "end", 2.4 })
		frame = frame + 40
	else
		frame, top = ramp(at, fixture, indicator.templates, frame, 2)
		frame = frame + 12

		for i = 1, #indicator.templates do
			at(frame, { "progress", indicator.templates[i], 0.5 })
		end

		frame = frame + 20
	end

	at(frame, { "set", "dot_numbers_only", not combo.numbers_only })
	frame = frame + 15
	at(frame, { "set", "dot_text_font_size", 10 })
	at(frame, { "set", "debuff_text_font_size", 10 })
	frame = frame + 15
	at(frame, { "set", "dot_text_font_size", 24 })
	at(frame, { "set", "debuff_text_font_size", 24 })
	frame = frame + 15
	at(frame, { "feature", "show_info_label", not combo.info })
	frame = frame + 15
	at(frame, { "feature", "show_info_label", combo.info })
	frame = frame + 10

	if setting then
		-- Another mode between two polls and back.
		local other = value == "stacks" and "time" or "stacks"

		if setting == "warpfire_color_option" then
			other = value == "warpfire_color_option_one" and "warpfire_color_option_five" or "warpfire_color_option_one"
		end

		at(frame, { "set", setting, other })
		at(frame + 3, { "set", setting, value })
		frame = frame + 20
	end

	if indicator.stagger then
		at(frame, { "stagger", "end", 0.3 })
		frame = frame + 40
		at(frame, { "stagger", "blackboard", 1 })
		frame = frame + 20
		at(frame, { "stagger", "blackboard", false })
		frame = frame + 20
	else
		for i = 1, #indicator.templates do
			at(frame, { "progress", indicator.templates[i], 0.02 })
			at(frame + 15, { "progress", indicator.templates[i], 0 })
		end

		frame = frame + 30
		frame = drain(at, indicator.templates, top, frame, 2) + 20
	end

	return {
		name = string.format("A %s %s=%s numbers_only=%s fonts=%d/%d info=%s", indicator.id, setting or "-",
			tostring(value), tostring(combo.numbers_only), combo.dot_font, combo.debuff_font, tostring(combo.info)),
		group = "A",
		options = {
			settings = settings,
			features = { show_info_label = combo.info },
			breed = indicator.breed and Parity.BREEDS[indicator.breed] or nil,
			fake = { expire = false },
			bosses = boss and { { 305, 0 } } or nil,
		},
		frames = frame,
		events = events,
	}
end

function Scenarios.load(t)
	Parity = dofile(t.root .. "tests/Healthbars/support/status_parity.lua")
	UNSET = Parity.UNSET

	return Scenarios
end

-- Every indicator in its frozen display values (FROZEN_MODES; the live dropdown for an indicator
-- appended to INDICATORS since, none without a display setting), then increment 14's timer runs,
-- then the values added since: each value of an indicator's `mode` that its frozen list lacks, every
-- value of a `mode` that is not the frozen setting. The running index k goes on, so the earlier runs
-- keep their settings combinations.
function Scenarios.group_a(t)
	local fixture = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua")
	local list = {}
	local k = 0

	local function run(indicator, setting, value)
		k = k + 1
		list[#list + 1] = indicator_run(fixture, indicator, setting, value, COMBOS[k % #COMBOS + 1], k % 2 == 0)
	end

	for i = 1, #INDICATORS do
		local indicator = INDICATORS[i]
		local frozen = FROZEN_BY_ID[indicator.id]

		if frozen then
			local values = frozen_values(frozen)

			for j = 1, #values do
				run(indicator, frozen[2], values[j])
			end
		elseif indicator.mode then
			local values = mode_values(t, indicator.mode, indicator.outside)

			for j = 1, #values do
				run(indicator, indicator.mode, values[j])
			end
		else
			run(indicator, nil, false)
		end
	end

	-- Increment 14, the timer model: the times of windows and drains on a host.
	do
		-- A window's duration() with extra_duration (add_duration_of_stacking_buff): Brittleness's
		-- sources, Skullcrusher, Thunderstrike and Empyric Shock, lengthened, stepped and shortened
		-- again; the shotgun's special shell is the soonest for a while.
		local events, at = new_events()

		at(2, { "add", "rending_debuff", 4 })
		at(2, { "add", "increase_damage_received_while_staggered", 3 })
		at(2, { "add", "increase_impact_received_while_staggered", 2 })
		at(2, { "add", "psyker_force_staff_quick_attack_debuff", 2 })
		at(20, { "add_duration", "rending_debuff", 3 })
		at(20, { "add_duration", "increase_damage_received_while_staggered", 2.5 })
		at(30, { "add_duration", "psyker_force_staff_quick_attack_debuff", 4 })
		at(40, { "add", "shotgun_special_rending_debuff" })
		at(60, { "progress", "rending_debuff", 0.5 })
		at(60, { "progress", "increase_impact_received_while_staggered", 0.5 })
		at(75, { "remove", "shotgun_special_rending_debuff" })
		at(90, { "add_duration", "rending_debuff", -3 })
		at(110, { "progress", "increase_damage_received_while_staggered", 0.02 })
		at(110, { "progress", "psyker_force_staff_quick_attack_debuff", 0.02 })
		at(140, { "clear" })
		list[#list + 1] = { name = "A timer window: extra_duration lengthens a window", group = "A",
			options = { settings = { brittleness_indicator_display = "time", skullcrusher_display = "time",
				thunderstrike_display = "time", empyric_shock_display = "time" }, fake = { expire = false },
				bosses = { { 305, 0 } } },
			frames = 160, events = events }
	end

	do
		-- Drains whose window an owner's burning-duration stat lengthens (x2.6, Mortis' boons at their
		-- most): Phosphor Burn and Sanctification; Chordclaw Bleed, without the burning keyword, keeps
		-- its own. Stepped through the window, into the tail and out.
		local events, at = new_events()

		at(2, { "add", "phosphor_burn", 1, 2.6 })
		at(2, { "add", "holy", 4, 2.6 })
		at(2, { "add", "bleed_long", 3, 2.6 })
		at(30, { "progress", "phosphor_burn", 0.5 })
		at(30, { "progress", "holy", 0.5 })
		at(30, { "progress", "bleed_long", 0.5 })
		at(60, { "progress", "phosphor_burn", 0.02 })
		at(60, { "progress", "holy", 0 })
		at(60, { "progress", "bleed_long", 0.02 })
		at(90, { "progress", "phosphor_burn", 0 })
		at(90, { "progress", "bleed_long", 0 })
		at(120, { "remove", "holy", 2 })
		at(140, { "remove", "bleed_long", 3 })
		at(160, { "clear" })
		list[#list + 1] = { name = "A timer window: a burning owner's multiplier lengthens a drain's window",
			group = "A", options = { settings = { phosphor_burn_display = "time", sanctification_display = "time",
				chordclaw_bleed_display = "time" }, fake = { expire = false }, bosses = { { 305, 0 } } },
			frames = 180, events = events }
	end

	do
		-- The Mortis grenade's Brittleness has no duration: alone it shows no number in Time (s), and
		-- with a timed source that source's time.
		local events, at = new_events()

		at(2, { "add", "hordes_buff_grenade_explosion_applies_rending_debuff_effect", 2 })
		at(30, { "add", "rending_debuff", 2 })
		at(50, { "progress", "rending_debuff", 0.5 })
		at(70, { "remove", "rending_debuff", 2 })
		at(100, { "clear" })
		list[#list + 1] = { name = "A timer no duration: the Mortis grenade's Brittleness alone", group = "A",
			options = { settings = { brittleness_indicator_display = "time" }, fake = { expire = false },
				bosses = { { 305, 0 } } },
			frames = 120, events = events }
	end

	-- The values added since, last, so every earlier run keeps its place (increment 14: Time (s) of
	-- Bleed, Burn and Toxin, and Warpfire's display setting).
	for i = 1, #INDICATORS do
		local indicator = INDICATORS[i]
		local frozen = FROZEN_BY_ID[indicator.id]

		if frozen and indicator.mode then
			local values = mode_values(t, indicator.mode, indicator.outside)
			local known = {}

			if frozen[2] == indicator.mode then
				for j = 1, #frozen[3] do
					known[frozen[3][j]] = true
				end

				known[UNSET] = true
			end

			for j = 1, #values do
				if not known[values[j]] then
					run(indicator, indicator.mode, values[j])
				end
			end
		end
	end

	return list
end

-- Every tracked buff at once on a Weapon Malfunction breed with Flak armour and Stagger on: nine
-- debuffs (the ninth is dropped) and six DoTs, then the debuffs go one by one (the rows swap back).
local function everything(fixture, name, options)
	local events, at = new_events()
	local dots = { "bleed", "bleed_long", "flamer_assault", "phosphor_burn", "warp_fire", "neurotoxin_interval_buff" }
	local debuffs = { "rending_debuff", "increase_damage_taken", "ogryn_staggering_damage_taken_increase",
		"increase_damage_received_while_staggered", "increase_impact_received_while_staggered",
		"psyker_force_staff_quick_attack_debuff", "shock_effect", "minion_weapon_malfunction" }

	at(2, { "stagger", "end", 30 })

	for i = 1, #dots do
		at(2 + i, { "add", dots[i], 2 })
	end

	for i = 1, #debuffs do
		at(10 + 2 * i, { "add", debuffs[i], 3 })
	end

	local frame = 60

	for i = 1, #debuffs do
		at(frame, { "remove", debuffs[i], overflow(fixture, debuffs[i]) })
		frame = frame + 9
	end

	at(frame, { "stagger", "end", 0 })
	frame = frame + 20

	for i = 1, #debuffs do
		at(frame, { "add", debuffs[i] })
	end

	at(frame + 30, { "clear" })

	return {
		name = name,
		group = "B",
		options = options,
		frames = frame + 60,
		events = events,
	}
end

function Scenarios.group_b(t)
	local fixture = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua")
	local BREEDS = Parity.BREEDS
	local list = {}

	-- Two boss bars: a Plague Ogryn on the top bar's two rows (6 DoTs and 8 debuffs, which the oracle
	-- placed in full) and the stand-in jammed gunner on a lower bar's single row, every indicator
	-- (15: the oracle left 7 out, so those frames take the pair's reduced check).
	for _, numbers_only in ipairs({ false, true }) do
		list[#list + 1] = everything(fixture, "B everything at once, numbers_only=" .. tostring(numbers_only), {
			breed = BREEDS.gunner,
			settings = { stagger = true, dot_numbers_only = numbers_only },
			features = { show_info_label = numbers_only },
			bosses = { { 305, 0 }, { 228, -38.5, offset = { 0, 40, 0 } } },
			boss_targets = { BREEDS.plague_ogryn, BREEDS.jammed_gunner },
		})
	end

	list[#list + 1] = everything(fixture, "B everything at once, methods only, keywords a frame late", {
		breed = BREEDS.gunner,
		settings = { stagger = true },
		fake = { variant = "methods_only", delay_keywords = true },
		bosses = { { 305, 0 } },
	})

	do
		local events, at = new_events()

		-- DoTs only, then a debuff arrives (the DoTs move to the second row) and goes.
		at(2, { "add", "bleed", 3 })
		at(4, { "add", "flamer_assault", 5 })
		at(30, { "add", "increase_damage_received_while_staggered", 2 })
		at(60, { "remove", "increase_damage_received_while_staggered", 2 })
		-- Debuffs only.
		at(90, { "clear" })
		at(92, { "add", "rending_debuff", 4 })
		at(94, { "add", "increase_damage_taken", 2 })
		at(120, { "add", "bleed_long", 1 })
		at(150, { "clear" })
		list[#list + 1] = { name = "B rows: DoTs only, debuffs only, the swap", group = "B",
			options = { features = { show_info_label = true }, bosses = { { 305, 0 } } }, frames = 180,
			events = events }
	end

	do
		local events, at = new_events()

		-- Electrocuted from a constant keyword, then the keyword's first buff changes while the
		-- keyword stays, then a conditional keyword, on and off.
		at(2, { "add", "shock_effect" })
		at(30, { "add", "psyker_protectorate_spread_chain_lightning_interval" })
		at(50, { "remove", "shock_effect" })
		at(70, { "add", "cryptic_overload_keystone_increase_damage_taken_debuff" })
		at(90, { "clear" })
		at(100, { "add", "fixture_conditional_electrocuted" })
		at(120, { "condition", "fixture_conditional_electrocuted", true })
		at(150, { "condition", "fixture_conditional_electrocuted", false })
		at(170, { "condition", "fixture_conditional_electrocuted", true })
		at(171, { "add", "shock_effect" })
		at(200, { "clear" })
		-- The keyword's buff changes while the debuffs are hidden for this enemy: the signature keeps
		-- the old buff's name, so showing them again restarts the visibility window.
		at(210, { "add", "shock_effect" })
		at(240, { "feature", "show_debuffs", false })
		at(240, { "feature", "show_dots", false })
		at(250, { "remove", "shock_effect" })
		at(250, { "add", "psyker_protectorate_spread_chain_lightning_interval" })
		at(290, { "feature", "show_debuffs", true })
		at(290, { "feature", "show_dots", true })
		at(330, { "clear" })

		for _, late in ipairs({ false, true }) do
			list[#list + 1] = { name = "B Electrocuted keywords, late=" .. tostring(late), group = "B",
				options = { fake = { delay_keywords = late, expire = false }, bosses = { { 305, 0 } } }, frames = 420,
				events = events }
		end
	end

	do
		local events, at = new_events()

		-- Sanctification alone, with Burn, alone again: never Burn.
		at(2, { "add", "holy", 4 })
		at(30, { "add", "flamer_assault", 2 })
		at(60, { "remove", "flamer_assault", 2 })
		at(90, { "clear" })
		list[#list + 1] = { name = "B Sanctification with and without Burn", group = "B",
			options = { fake = { expire = false } }, frames = 120, events = events }
	end

	do
		-- Increased damage taken at its colour steps and rounding edges, each value from scratch.
		local values = {
			{ { "ogryn_recieve_damage_taken_increase_debuff", 1 } },                       -- 14.999999999999991 %
			{ { "increase_damage_taken", 3 } },                                            -- 30
			{ { "increase_damage_taken", 3 }, { "ogryn_recieve_damage_taken_increase_debuff", 1 } }, -- 45
			{ { "increase_damage_taken", 6 } },                                            -- 60
			{ { "adamant_drone_enemy_debuff", 1 }, { "psyker_discharge_damage_debuff", 1 } }, -- 26.4999...
			{ { "ogryn_recieve_damage_taken_increase_debuff", 1 }, { "ogryn_taunt_increased_damage_taken_buff", 1 } }, -- 38
			{ { "veteran_improved_tag_debuff", 8 } },                                      -- 1.05^6
			{ { "psyker_protectorate_spread_chain_lightning_interval_improved", 1 },
				{ "psyker_heavy_swings_shock_improved", 1 } },                              -- Enfeeble x1.21
			{ { "psyker_protectorate_spread_chain_lightning_interval_improved", 1 },
				{ "psyker_protectorate_spread_charged_chain_lightning_interval_improved", 1 },
				{ "psyker_heavy_swings_shock_improved", 1 } },                              -- Enfeeble x1.331
			-- One Enfeeble template from two Psykers: one instance at 2 stacks (an externally controlled
			-- add passes the cap), still x1.10.
			{ { "psyker_protectorate_spread_chain_lightning_interval_improved", 2, "stacks" } },
			{ { "adamant_whistle_electrocution", 1 } },                                    -- Remote Detonation 10
			{ { "psyker_heavy_swings_shock_improved", 1 }, { "adamant_whistle_electrocution", 1 } }, -- 21
			{ { "ogryn_recieve_damage_taken_increase_debuff", 1 }, { "ogryn_taunt_increased_damage_taken_buff", 1 },
				{ "adamant_whistle_electrocution", 1 } },                                  -- 51.800000000000004
			{ { "hordes_buff_increase_next_hit_damage", 1 } },                              -- Mortis next hit 250
			{ { "ogryn_recieve_damage_taken_increase_debuff", 1 }, { "hordes_buff_increase_next_hit_damage", 1 } }, -- 265
			-- The Icon of Purity: x1.15, and x1.30 once a context event moves the banner near.
			{ { BANNER, 1 } },                                                             -- 14.999999999999991
			{ { BANNER, 1 }, NEAR },                                                       -- 30.000000000000004
			{ { "ogryn_recieve_damage_taken_increase_debuff", 1 }, { BANNER, 1 } },        -- 32.249999999999979
			{ { "ogryn_recieve_damage_taken_increase_debuff", 1 }, { BANNER, 1 }, NEAR },  -- 49.499999999999986
			{ { "ogryn_taunt_increased_damage_taken_buff", 1 }, { BANNER, 1 }, NEAR },     -- 56.000000000000007
			{ { "adamant_whistle_electrocution", 1 }, { BANNER, 1 } },                     -- 26.499999999999989
			{ { "ogryn_recieve_damage_taken_increase_debuff", 1 }, { "adamant_whistle_electrocution", 1 },
				{ BANNER, 1 } },                                                           -- 45.47499999999998
			{ { "veteran_improved_tag_debuff", 6 }, { BANNER, 1 }, NEAR },                 -- 74.212433281250071
			{ { "psyker_protectorate_spread_chain_lightning_interval_improved", 1 },
				{ "psyker_heavy_swings_shock_improved", 1 }, { "adamant_whistle_electrocution", 1 }, { BANNER, 1 },
				NEAR },                                                                    -- 73.030000000000058
			{ { "hordes_buff_broker_flash_grenade_increase_damage_taken_effect", 8 }, { "increase_damage_taken", 10 } },
			-- (1 + (0.2 + 0.15)) * 1.1: 48.500000000000028 % shows "49%", where (1 + 0.2 + 0.15) * 1.1
			-- would show "48%".
			{ { "increase_damage_taken", 2 }, { "cryptic_servo_skull_debuff", 1 }, { "psyker_discharge_damage_debuff", 1 } },
		}

		for _, mode in ipairs({ "icon_text", "icon_only" }) do
			local events, at = new_events()
			local frame = 2

			for i = 1, #values do
				for j = 1, #values[i] do
					local row = values[i][j]

					-- { name, n }: n applications; { name, n, "stacks" }: its stack count set to n; a
					-- context event as it is.
					if row[1] == "context" then
						at(frame + j, row)
					elseif row[3] == "stacks" then
						at(frame + j, { "stacks", row[1], row[2] })
					else
						at(frame + j, { "add", row[1], row[2] })
					end
				end

				frame = frame + 30
				at(frame, { "clear" })
				frame = frame + 10
			end

			list[#list + 1] = { name = "B damage taken values, " .. mode, group = "B",
				options = { settings = { damage_taken_display = mode }, fake = { expire = false },
					bosses = { { 305, 0 } } }, frames = frame + 10, events = events }
		end
	end

	do
		-- The Icon of Purity on a Plague Ogryn with its boss bar: the banner's tier follows its template
		-- context with no buff added or removed (near, far, no banner unit, near again), with Soften
		-- Them Up and without; once with the raw fields, once through the getters only.
		local events, at = new_events()

		at(2, { "add", BANNER })                                                  -- 15 %
		at(30, { "context", BANNER, "source_unit", "banner_near" })               -- 30 %
		at(60, { "add", "ogryn_recieve_damage_taken_increase_debuff" })           -- 49 %
		at(90, { "context", BANNER, "source_unit", "banner_far" })                -- 32 %
		at(120, { "context", BANNER, "source_unit", false })                      -- 32 %
		at(150, { "context", BANNER, "source_unit", "banner_near" })              -- 49 %
		at(180, { "remove", BANNER })                                             -- 15 %
		at(210, { "clear" })

		for _, variant in ipairs({ false, "methods_only" }) do
			list[#list + 1] = { name = "B Icon of Purity tiers, " .. (variant or "raw fields"), group = "B",
				options = { breed = BREEDS.plague_ogryn, fake = { expire = false, variant = variant or nil },
					bosses = { { 305, 0 } } }, frames = 240, events = events }
		end
	end

	do
		-- The Hive Scum passives' Brittleness on a Crusher (Carapace): Crack Shot's stacks past their cap
		-- of 2 (20 %), Structural Damage's (40 %), rending_debuff's on top (60 %), in each of the four
		-- display modes, then their time running down and the stacks going one by one.
		local events, at = new_events()
		local ranged = "broker_passive_ranged_apply_brittleness_stack"
		local melee = "broker_passive_melee_apply_brittleness_stack"
		local frame = 2

		for _ = 1, 3 do
			at(frame, { "add", ranged })
			frame = frame + 3
		end

		frame = frame + 20

		for _ = 1, 2 do
			at(frame, { "add", melee })
			frame = frame + 3
		end

		frame = frame + 20
		at(frame, { "add", "rending_debuff", 8 })
		frame = frame + 20

		for _, mode in ipairs({ "stacks", "icon_only", "time", "icon_text" }) do
			at(frame, { "set", "brittleness_indicator_display", mode })
			frame = frame + 20
		end

		at(frame, { "set", "brittleness_indicator_display", "time" })

		for _, progress in ipairs({ 0.8, 0.5, 0.2, 0 }) do
			at(frame, { "progress", ranged, progress })
			at(frame + 5, { "progress", melee, progress })
			frame = frame + 20
		end

		for _ = 1, 2 do
			at(frame, { "remove", ranged })
			at(frame + 10, { "remove", melee })
			frame = frame + 20
		end

		at(frame, { "clear" })
		list[#list + 1] = { name = "B Hive Scum Brittleness", group = "B",
			options = { breed = BREEDS.crusher, fake = { expire = false }, bosses = { { 305, 0 } } },
			frames = frame + 20, events = events }
	end

	do
		-- Nuncio-Aquila + Focus Target x1 + Enfeeble and Nuncio-Aquila + Warp Rupture + Focus Target x1
		-- multiply to different doubles that print the same. The swap happens while both categories
		-- are off (the list is cleared without a poll, its signature kept), then while they are on,
		-- and the enemy dies.
		local events, at = new_events()

		at(2, { "add", "adamant_drone_enemy_debuff" })
		at(2, { "add", "veteran_improved_tag_debuff" })
		at(2, { "add", "psyker_protectorate_spread_chain_lightning_interval_improved" })
		at(30, { "feature", "show_debuffs", false })
		at(30, { "feature", "show_dots", false })
		at(40, { "remove", "psyker_protectorate_spread_chain_lightning_interval_improved" })
		at(40, { "add", "psyker_discharge_damage_debuff" })
		at(60, { "feature", "show_debuffs", true })
		at(60, { "feature", "show_dots", true })
		at(120, { "remove", "psyker_discharge_damage_debuff" })
		at(120, { "add", "psyker_protectorate_spread_chain_lightning_interval_improved" })
		at(200, { "remove", "psyker_protectorate_spread_chain_lightning_interval_improved" })
		at(200, { "add", "psyker_discharge_damage_debuff" })
		at(260, { "damage", 300 })
		at(400, { "kill" })
		-- Electrocuted is off: Enfeeble's buff carries an electrocuted keyword, Warp Rupture's does not.
		list[#list + 1] = { name = "B equal-printing damage taken swap", group = "B",
			options = { fake = { expire = false }, settings = { post_kill_display_duration = 2, electrocuted = false } },
			frames = 560, events = events }
	end

	do
		-- Increment 14: Sanctification paused by its infinite-duration keyword (holy's
		-- conditional_infinite_duration_func, no game file grants it at 1.14.3), with the game's buff
		-- timing: unknown while it holds, its drain before and after.
		local events, at = new_events()

		at(2, { "add", "holy", 5 })
		at(20, { "keyword", "infinite_holy_debuff", true })
		at(140, { "keyword", "infinite_holy_debuff", false })
		at(200, { "add", "holy", 2 })
		at(260, { "keyword", "infinite_holy_debuff", true })
		at(300, { "keyword", "infinite_holy_debuff", false })
		list[#list + 1] = { name = "B timer paused: Sanctification held by its infinite-duration keyword", group = "B",
			options = { settings = { sanctification_display = "time" }, fake = { timing = "game" },
				bosses = { { 305, 0 } } },
			frames = 720, events = events }
	end

	do
		-- Increment 14: drains with the game's buff timing, at uneven frame times (every tick drifts by
		-- up to its frame): Chordclaw Bleed, Phosphor Burn moved to its window's end, Sanctification of
		-- a burning owner, each renewed mid-drain; with a window debuff that expires whole.
		local events, at = new_events()

		at(2, { "add", "bleed_long", 6 })
		at(2, { "add", "phosphor_burn", 1 })
		at(2, { "add", "holy", 6, 1.6 })
		at(2, { "add", "rending_debuff", 3 })
		at(30, { "progress", "phosphor_burn", 0.05 })
		at(200, { "add", "holy", 2 })
		at(300, { "add", "phosphor_burn", 1 })
		at(330, { "progress", "phosphor_burn", 0.02 })
		at(420, { "add", "bleed_long", 1 })
		list[#list + 1] = { name = "B timer drains with the game's ticks", group = "B",
			options = { settings = { chordclaw_bleed_display = "time", phosphor_burn_display = "time",
				sanctification_display = "time", brittleness_indicator_display = "time" }, fake = { timing = "game" },
				bosses = { { 305, 0 } } },
			dt = function(frame)
				return frame % 5 == 0 and 1 / 30 or frame % 3 == 0 and 1 / 144 or 1 / 60
			end,
			frames = 1100, events = events }
	end

	do
		-- Increment 14 (#159): Bleed, Burn, Warpfire and Toxin in Time (s) with the game's buff timing,
		-- at uneven frame times: Burn from an owner with Mortis' four burning-duration boons (x2.6), held
		-- for a while by its infinite-duration keyword (flamer_assault's
		-- conditional_infinite_duration_func; no game file grants it at 1.14.3), Toxin's long and short
		-- templates (its time is the last one's), each renewed mid-drain.
		local events, at = new_events()

		at(2, { "add", "bleed", 5 })
		at(2, { "add", "flamer_assault", 4, 2.6 })
		at(2, { "add", "warp_fire", 3 })
		at(2, { "add", "neurotoxin_interval_buff", 3 })
		at(2, { "add", "neurotoxin_interval_buff2", 4 })
		at(150, { "keyword", "infinite_flamer_assault_debuff", true })
		at(200, { "add", "bleed", 2 })
		at(260, { "keyword", "infinite_flamer_assault_debuff", false })
		at(320, { "add", "neurotoxin_interval_buff3", 2 })
		at(400, { "add", "warp_fire", 1 })
		list[#list + 1] = { name = "B timer Bleed, Burn, Warpfire and Toxin drain with the game's ticks", group = "B",
			options = { settings = { bleed_display = "time", burn_display = "time", warpfire_display = "time",
				toxin_display = "time" }, fake = { timing = "game" }, bosses = { { 305, 0 } } },
			dt = function(frame)
				return frame % 5 == 0 and 1 / 30 or frame % 3 == 0 and 1 / 144 or 1 / 60
			end,
			frames = 1100, events = events }
	end

	return list
end

function Scenarios.group_c(t)
	local list = {}

	do
		-- Time (s) chosen between two polls: the text stays empty until the next poll computes it.
		local events, at = new_events()

		at(2, { "add", "increase_damage_received_while_staggered", 3 })
		at(2, { "add", "bleed_long", 2 })

		for f = 20, 120, 13 do
			at(f, { "set", "skullcrusher_display", f % 2 == 0 and "time" or "stacks" })
			at(f + 1, { "set", "chordclaw_bleed_display", f % 2 == 0 and "time" or "stacks" })
		end

		list[#list + 1] = { name = "C mode switches between polls", group = "C",
			options = { fake = { expire = false }, bosses = { { 305, 0 } } }, frames = 150, events = events }
	end

	do
		-- A toggle off mid-effect: the indicator stays until the next poll.
		local events, at = new_events()

		at(2, { "add", "bleed", 3 })
		at(2, { "add", "rending_debuff", 5 })
		at(31, { "set", "bleed", false })
		at(52, { "set", "brittleness_indicator", false })
		at(80, { "set", "bleed", true })
		at(81, { "set", "brittleness_indicator", true })
		list[#list + 1] = { name = "C toggles off and on mid-effect", group = "C",
			options = { fake = { expire = false }, bosses = { { 305, 0 } } }, frames = 120, events = events }
	end

	do
		-- Per-enemy categories off and on with steady values.
		local events, at = new_events()

		at(2, { "add", "bleed", 3 })
		at(2, { "add", "rending_debuff", 5 })
		at(30, { "feature", "show_dots", false })
		at(50, { "feature", "show_dots", true })
		at(70, { "feature", "show_debuffs", false })
		at(71, { "feature", "show_dots", false })
		at(100, { "feature", "show_debuffs", true })
		at(101, { "feature", "show_dots", true })
		list[#list + 1] = { name = "C categories off and on with steady values", group = "C",
			options = { fake = { expire = false } }, frames = 140, events = events }
	end

	do
		-- Full debug without a revision: every toggle off, then full debug shows them all.
		local events, at = new_events()
		local settings = { stagger = false }

		for i = 1, #TOGGLES do
			settings[TOGGLES[i]] = false
		end

		at(2, { "add", "bleed", 3 })
		at(2, { "add", "rending_debuff", 5 })
		at(2, { "stagger", "end", 5 })
		at(20, { "full_debug", true })
		at(60, { "full_debug", false })
		at(90, { "full_debug", true })
		at(91, { "feature", "show_dots", false })
		at(120, { "full_debug", false })
		list[#list + 1] = { name = "C full debug without a settings revision", group = "C",
			options = { settings = settings, features = { show_dots = true, show_debuffs = true },
				fake = { expire = false }, bosses = { { 305, 0 } } }, frames = 150, events = events }
	end

	do
		-- Effects shown, the categories off (the list is cleared, its signature kept), every toggle
		-- off, the categories on again: the stale signature is reported as gone.
		local events, at = new_events()

		at(2, { "add", "bleed", 3 })
		at(2, { "add", "rending_debuff", 5 })
		at(40, { "feature", "show_dots", false })
		at(40, { "feature", "show_debuffs", false })

		for i = 1, #TOGGLES do
			at(50, { "set", TOGGLES[i], false })
		end

		at(400, { "feature", "show_dots", true })
		at(400, { "feature", "show_debuffs", true })
		at(800, { "set", "bleed", true })
		list[#list + 1] = { name = "C every toggle off, categories on with a stale signature", group = "C",
			options = { fake = { expire = false } }, frames = 900, events = events }
	end

	do
		-- A settings reset in DMF's order (one change per setting, all in one frame), and a slider
		-- dragged: a revision every frame. Sanctification shows in its third colour until the reset.
		local defaults = Parity.defaults(t)
		local events, at = new_events()
		local settings = { dot_numbers_only = true, dot_text_font_size = 20, debuff_text_font_size = 11,
			skullcrusher_display = "percent", bleed_display = "icon_only", stagger = true,
			sanctification_color_option = "sanctification_color_option_three" }

		at(2, { "add", "bleed", 3 })
		at(2, { "add", "increase_damage_received_while_staggered", 4 })
		at(2, { "add", "holy", 3 })
		at(2, { "stagger", "end", 10 })

		for i = 1, #STATUS_SETTINGS do
			local id = STATUS_SETTINGS[i]
			local value = defaults[id]

			at(40, { "set", id, value == nil and UNSET or value })
		end

		-- DMF then calls on_settings_reset, one more revision.
		at(40, { "revision" })

		for f = 70, 130 do
			at(f, { "set", "dot_text_font_size", 10 + f % 15 })
			at(f, { "set", "debuff_text_font_size", 24 - f % 15 })
		end

		list[#list + 1] = { name = "C settings reset and a slider storm", group = "C",
			options = { settings = settings, fake = { expire = false }, bosses = { { 305, 0 } } }, frames = 160,
			events = events }
	end

	return list
end

function Scenarios.group_d()
	local list = {}

	for _, post_kill in ipairs({ 0, 1, 5 }) do
		for _, dps in ipairs({ false, true }) do
			local events, at = new_events()

			at(2, { "add", "bleed", 3 })
			at(2, { "add", "rending_debuff", 5 })
			at(10, { "damage", 200 })
			at(40, { "kill" })
			at(60, { "add", "bleed", 1 })
			list[#list + 1] = { name = string.format("D death with effects, post-kill %d s, DPS %s", post_kill,
				tostring(dps)), group = "D",
				options = { settings = { post_kill_display_duration = post_kill, dps_report_duration = 3, show_dps = dps },
					features = { show_dps = dps, show_damage_numbers = true, show_info_label = true },
					fake = { expire = false } },
				frames = 480, events = events }
		end
	end

	do
		local events, at = new_events()

		at(20, { "add", "bleed", 1 })
		at(50, { "remove", "rending_debuff", 2 })
		list[#list + 1] = { name = "D marker created over existing effects", group = "D",
			options = {
				before = function(fake)
					fake:add("bleed", 0, 4)
					fake:add("rending_debuff", 0, 3)
					fake:add("shock_effect", 0)
				end,
				fake = { expire = false },
			},
			frames = 90, events = events }
	end

	do
		local events, at = new_events()

		at(2, { "add", "bleed", 2 })
		at(30, { "buff_extension", true })
		at(60, { "buff_extension", false })
		at(90, { "buff_extension", true })
		list[#list + 1] = { name = "D a unit without a buff extension", group = "D",
			options = { no_buffs = true, settings = { stagger = true }, fake = { expire = false },
				bosses = { { 305, 0 } } },
			frames = 120, events = events }
	end

	do
		local events, at = new_events()

		at(2, { "add", "bleed", 2 })
		at(2, { "add", "increase_damage_taken", 2 })

		for f = 10, 200, 17 do
			at(f, { "damage", 25 })
			at(f + 5, { "shield", (f * 7) % 400 })
		end

		list[#list + 1] = { name = "D damage and shield changes during effects", group = "D",
			options = { shield = { 300, 400 }, features = { show_damage_numbers = true }, fake = { expire = false } },
			frames = 240, events = events }
	end

	return list
end

function Scenarios.group_e()
	local list = {}
	local BREEDS = Parity.BREEDS

	for _, key in ipairs({ "executor", "poxwalker", "crusher", "gunner", "plague_ogryn" }) do
		local events, at = new_events()

		at(2, { "add", "rending_debuff", 6 })
		at(4, { "add", "minion_weapon_malfunction" })
		at(6, { "add", "shotgun_special_rending_debuff" })
		at(40, { "remove", "minion_weapon_malfunction" })
		at(60, { "clear" })
		list[#list + 1] = { name = "E breed " .. BREEDS[key].name, group = "E",
			options = { breed = BREEDS[key], fake = { expire = false } }, frames = 90, events = events }
	end

	return list
end

function Scenarios.group_f()
	local list = {}

	do
		local events, at = new_events()

		at(5, { "stagger", "end", 2.2 })
		at(40, { "set", "stagger_display", "icon_only" })
		at(70, { "set", "stagger_display", "time" })
		at(160, { "stagger", "blackboard", 1 })
		at(200, { "stagger", "blackboard", false })
		at(230, { "set", "stagger", false })
		at(232, { "full_debug", true })
		at(240, { "stagger", "end", 1 })
		at(300, { "set", "stagger", true })
		at(302, { "stagger", "end", 1 })
		list[#list + 1] = { name = "F host end time, blackboard, setting off under full debug", group = "F",
			options = { settings = { stagger = true }, bosses = { { 305, 0 } } }, frames = 420, events = events }
	end

	do
		local events, at = new_events()

		at(5, { "stagger", "estimate", "stagger_a" })
		at(60, { "stagger", "anim_state", "idle" })
		at(100, { "stagger", "estimate", "stagger_b" })
		at(150, { "add", "bleed", 2 })
		list[#list + 1] = { name = "F Animation Events estimate", group = "F",
			options = { settings = { stagger = true }, bosses = { { 305, 0 } } }, frames = 480, events = events }
	end

	return list
end

function Scenarios.group_g()
	local list = {}
	local BREEDS = Parity.BREEDS
	local three = { { 305, 0 }, { 228, -38.5 }, { 228, 38.5 } }

	for _, offset in ipairs({ false, { 0, 0, 0 }, { 0, 40, 0 } }) do
		local events, at = new_events()

		at(2, { "add", "bleed", 3 })
		at(3, { "add", "flamer_assault", 2 })
		at(30, { "add", "rending_debuff", 5 })
		at(40, { "add", "increase_damage_taken", 2 })
		at(60, { "boss_offset", 1, { 0, 50, 0 } })
		at(90, { "boss_offset", 1, false })
		at(120, { "boss_hide", 1 })
		at(150, { "remove", "rending_debuff", 5 })
		at(180, { "set", "show_vanilla_boss_bar_indicators", false })
		at(200, { "set", "show_vanilla_boss_bar_indicators", true })
		list[#list + 1] = { name = "G one bar, offset " .. (offset and offset[2] or "nil"), group = "G",
			options = { fake = { expire = false }, bosses = { { 305, 0, offset = offset or nil } } }, frames = 240,
			events = events }
	end

	do
		local events, at = new_events()

		at(2, { "add", "bleed", 3 })
		at(2, { "add", "rending_debuff", 4 })
		-- Targets move between the widgets, as the boss element re-sorts its groups.
		at(40, { "boss_target", 1, 2 })
		at(40, { "boss_target", 2, 1 })
		at(70, { "boss_target", 3, false })
		at(100, { "boss_target", 3, 3 })
		at(130, { "despawn" })
		list[#list + 1] = { name = "G three bars, targets moved, a non-boss breed, a dead unit", group = "G",
			options = { fake = { expire = false }, bosses = three,
				boss_targets = { BREEDS.plague_ogryn, BREEDS.captain, BREEDS.executor } },
			frames = 160, events = events }
	end

	do
		local events, at = new_events()

		at(2, { "add", "bleed", 3 })
		at(30, { "buff_extension", false })
		at(50, { "buff_extension", true })
		at(80, { "reload" })
		at(110, { "add", "rending_debuff", 3 })
		list[#list + 1] = { name = "G no buff extension, a state from an older load", group = "G",
			options = { fake = { expire = false }, bosses = { { 305, 0 } } }, frames = 150, events = events }
	end

	do
		local events, at = new_events()

		at(2, { "add", "bleed", 3 })
		at(40, { "boss_hide", 1 })
		at(60, { "set", "show_vanilla_boss_bar_indicators", false })
		at(80, { "set", "show_vanilla_boss_bar_indicators", true })
		list[#list + 1] = { name = "G widgets without styles", group = "G",
			options = { fake = { expire = false }, bosses = { { 305, 0, styles = false }, { 228, 38.5, styles = false } } },
			frames = 100, events = events }
	end

	return list
end

-- The boss bars of Darktide 1.14 (Healthbars.lua's definitions hook: the single bar 640 wide, the
-- double bars 305 wide at -/+167.5), a Recolor-like bar on a lower row, and two 228-wide bars where
-- vanilla lays out the on-demand bars 4 and 5 (hud_element_boss_health.lua:463-482: x -/+170, y 180),
-- on the current side built as Healthbars.lua builds its on-demand bars' widget (the definition on
-- the extra_anchor_center node; the oracle's is its own 228-wide one): one row nearest the bar.
local H_BARS = {
	{ 640, 0 },
	{ 305, -167.5 },
	{ 305, 167.5 },
	{ 305, -167.5, offset = { -335, 55, 0 } },
	{ 228, 0, offset = { -170, 180, 0 }, scenegraph = "extra_anchor_center" },
	{ 228, 0, offset = { 170, 180, 0 }, scenegraph = "extra_anchor_center" },
}

-- Six bosses' effects, one set per unit, each telling its unit apart.
local H_EFFECTS = {
	{ { "bleed", 1 } },
	{ { "bleed", 2 }, { "rending_debuff", 2 } },
	{ { "flamer_assault", 3 } },
	{ { "bleed", 4 }, { "increase_damage_taken", 1 } },
	{ { "neurotoxin_interval_buff", 2 }, { "rending_debuff", 5 } },
	{ { "warp_fire", 1 }, { "bleed", 6 }, { "phosphor_burn", 1 } },
}

function Scenarios.group_h()
	local list = {}
	local BREEDS = Parity.BREEDS
	local breeds = { BREEDS.plague_ogryn, BREEDS.beast_of_nurgle, BREEDS.chaos_spawn, BREEDS.captain,
		BREEDS.plague_ogryn, BREEDS.beast_of_nurgle }

	-- The first `count` targets' breeds, one unit each.
	local function targets(count)
		return { unpack(breeds, 1, count) }
	end

	local function effects(at, frame, count)
		for j = 1, count do
			for _, effect in ipairs(H_EFFECTS[j]) do
				at(frame, { "add", effect[1], effect[2], unit = j })
			end
		end
	end

	-- Widget i shows target order[i] (false: none) from `frame` on.
	local function show(at, frame, order)
		for i = 1, #order do
			at(frame, { "boss_target", i, order[i] })
		end
	end

	do
		local events, at = new_events()

		effects(at, 2, 6)

		-- Every 20 frames the targets move one widget on, as a re-sort moves them.
		for k = 1, 8 do
			local order = {}

			for i = 1, 6 do
				order[i] = (i + k - 1) % 6 + 1
			end

			show(at, 20 * k, order)
		end

		-- Stacks change on targets while they show elsewhere.
		at(50, { "add", "bleed", 3, unit = 1 })
		at(90, { "remove", "rending_debuff", 2, unit = 5 })
		at(130, { "stacks", "bleed", 9, unit = 6 })
		list[#list + 1] = { name = "H six targets trade the bars every 20 frames", group = "H",
			options = { fake = { expire = false }, bosses = H_BARS, boss_targets = targets(6), boss_units = 6 },
			frames = 180, events = events }
	end

	do
		local events, at = new_events()

		effects(at, 2, 5)
		show(at, 1, { 1, 2, 3, 4, 5, false })
		-- Target 2 ends: every later target moves down one bar.
		show(at, 40, { 1, 3, 4, 5, false, false })
		-- Down to one bar: the remaining target moves to the single bar; then two again.
		show(at, 70, { 3, false, false, false, false, false })
		show(at, 100, { false, 3, 1, false, false, false })
		show(at, 130, { 1, false, false, false, false, false })
		show(at, 160, { false, 4, 1, 5, false, false })
		list[#list + 1] = { name = "H an end shifts the targets down, 2 -> 1 -> 2 bars", group = "H",
			options = { fake = { expire = false }, bosses = H_BARS, boss_targets = targets(5), boss_units = 5 },
			frames = 200, events = events }
	end

	do
		local events, at = new_events()

		effects(at, 2, 4)
		show(at, 1, { 1, 2, 3, 4, false, false })
		-- Widget 2 is hidden while its target shows on widget 5; the target changes there and comes
		-- back to widget 2.
		show(at, 30, { 1, false, 3, 4, 2, false })
		at(35, { "boss_hide", 2 })
		at(50, { "add", "flamer_assault", 2, unit = 2 })
		show(at, 70, { 1, 2, 3, 4, false, false })
		-- Target 4 is on no widget while a setting changes, and comes back.
		show(at, 90, { 1, 2, 3, false, false, false })
		at(100, { "set", "bleed_display", "icon_only" })
		at(105, { "set", "dot_numbers_only", true })
		show(at, 120, { 1, 2, 3, false, 4, false })
		-- A widget moved by another mod, and back.
		at(140, { "boss_offset", 1, { 0, 50, 0 } })
		at(150, { "boss_offset", 3, { 0, 55, 0 } })
		at(170, { "boss_offset", 1, false })
		at(180, { "boss_offset", 3, false })
		list[#list + 1] = { name = "H a hide, a target away while settings change, moved bars", group = "H",
			options = { fake = { expire = false }, bosses = H_BARS, boss_targets = targets(4), boss_units = 4 },
			frames = 200, events = events }
	end

	do
		local events, at = new_events()

		-- Brittleness as Time (s) on two targets that trade bars while it counts down (rending_debuff
		-- lasts 5 s), applied again later.
		at(2, { "add", "rending_debuff", 3, unit = 1 })
		at(2, { "add", "bleed", 2, unit = 2 })
		at(60, { "add", "rending_debuff", 1, unit = 2 })

		for k = 1, 10 do
			show(at, 30 * k, k % 2 == 0 and { false, 1, 2, false, false, false } or
				{ false, 2, 1, false, false, false })
		end

		at(200, { "add", "rending_debuff", 2, unit = 1 })
		list[#list + 1] = { name = "H a Time (s) countdown while the targets trade bars", group = "H",
			options = { settings = { brittleness_indicator_display = "time" }, bosses = H_BARS,
				boss_targets = targets(2), boss_units = 2 },
			frames = 330, events = events }
	end

	do
		local events, at = new_events()

		-- The marker leaves after its first update (its breed's features go off), so the first boss bar
		-- updated after a change resolves the settings: a key read before that misses the change there.
		at(2, { "feature", "enabled", false })
		effects(at, 2, 3)
		show(at, 1, { 1, 2, 3, false, false, false })
		at(40, { "set", "bleed_display", "icon_only" })
		at(64, { "set", "bleed_display", "stacks" })
		-- Bleed off; the Psykhanium's full-debug flag shows it again without a settings revision, and
		-- clearing the flag hides it again, while the targets trade bars.
		at(80, { "set", "bleed", false })
		at(100, { "full_debug", true })
		show(at, 110, { 2, 1, 3, false, false, false })
		at(130, { "full_debug", false })
		at(150, { "set", "bleed", true })
		at(172, { "set", "dot_numbers_only", true })
		list[#list + 1] = { name = "H settings and full debug while the boss bars resolve them", group = "H",
			options = { fake = { expire = false }, bosses = H_BARS, boss_targets = targets(3), boss_units = 3 },
			frames = 200, events = events }
	end

	return list
end

-- Park-Miller: every product stays below 2^53.
local function lcg(seed)
	local state = seed % 2147483646 + 1

	return function(n)
		state = state * 48271 % 2147483647

		return state % n
	end
end

-- Group R: `count` seeded runs of `frames` frames each, from seed `first` (default 1). The settings
-- of the indicators added after FUZZ_IDS (Sanctification's toggle, display and colour) change from a
-- generator of their own, and the display values increment 14 added (ADDED_MODES) from a third, each
-- frame's after the others, so every seed's other events stay as they were. Each run also has
-- added_events, the third generator's events as a set of their tables, which test_status_parity's
-- S10 test leaves out of its hash.
function Scenarios.fuzz(t, count, frames, first)
	local fixture = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua")
	local names = fixture.names
	local breeds = { "executor", "gunner", "poxwalker", "crusher" }
	-- The frozen indicators' display settings (FUZZ_IDS) with their frozen values (FROZEN_MODES).
	local modes = {}

	for i = 1, #FUZZ_IDS do
		local frozen = FROZEN_BY_ID[FUZZ_IDS[i]]

		if frozen then
			modes[#modes + 1] = { frozen[2], frozen_values(frozen) }
		end
	end

	local sanctification_modes = frozen_values(FROZEN_BY_ID.sanctification)
	local sanctification_colors = { "sanctification_color_option_one", "sanctification_color_option_two",
		"sanctification_color_option_three" }
	local added_modes = {}

	for i = 1, #ADDED_MODES do
		added_modes[i] = { ADDED_MODES[i][2], frozen_values(ADDED_MODES[i]) }
	end

	local list = {}

	first = first or 1

	for seed = first, first + count - 1 do
		local rnd = lcg(seed * 7919)
		local rnd_added = lcg(seed * 104729)
		local rnd_time = lcg(seed * 1299709)
		local events, at = new_events()
		local added_events = {}
		local dts = {}
		local death = seed % 3 == 0 and math.floor(frames * (0.6 + rnd(30) / 100)) or nil

		for f = 1, frames do
			if rnd(4) == 0 then
				at(f, { "add", names[1 + rnd(#names)], 1 + rnd(3) })
			end

			if rnd(12) == 0 then
				at(f, { "remove", names[1 + rnd(#names)], 1 + rnd(2) })
			end

			if rnd(30) == 0 then
				at(f, { "progress", names[1 + rnd(#names)], rnd(101) / 100 })
			end

			if rnd(80) == 0 then
				at(f, { "condition", "fixture_conditional_electrocuted", rnd(2) == 0 })
			end

			if rnd(150) == 0 then
				at(f, { "context", BANNER, "source_unit", ({ "banner_near", "banner_far", false })[1 + rnd(3)] })
			end

			if rnd(60) == 0 then
				local mode = modes[1 + rnd(#modes)]

				at(f, { "set", mode[1], mode[2][1 + rnd(#mode[2])] })
			end

			if rnd(140) == 0 then
				at(f, { "set", FUZZ_TOGGLES[1 + rnd(#FUZZ_TOGGLES)], rnd(4) ~= 0 })
			end

			if rnd(200) == 0 then
				at(f, { "set", "dot_numbers_only", rnd(2) == 0 })
			end

			if rnd(200) == 0 then
				at(f, { "set", rnd(2) == 0 and "dot_text_font_size" or "debuff_text_font_size", 10 + rnd(15) })
			end

			if rnd(120) == 0 then
				local feature = ({ "show_dots", "show_debuffs", "show_info_label" })[1 + rnd(3)]

				at(f, { "feature", feature, rnd(3) ~= 0 })
			end

			if rnd(300) == 0 then
				at(f, { "full_debug", rnd(2) == 0 })
			end

			if rnd(90) == 0 then
				at(f, { "stagger", "end", (2 + rnd(30)) / 10 })
			end

			if rnd(300) == 0 then
				at(f, { "stagger", "blackboard", rnd(2) == 0 and 1 or false })
			end

			if rnd(100) == 0 then
				at(f, { "damage", 10 + rnd(90) })
			end

			if rnd(400) == 0 then
				at(f, { "set", "warpfire_color_option", ({ "warpfire_color_option_one", "warpfire_color_option_two",
					"warpfire_color_option_three", "warpfire_color_option_four", "warpfire_color_option_five" })[1 + rnd(5)] })
			end

			if seed % 2 == 0 and rnd(250) == 0 then
				at(f, { "boss_offset", 1, rnd(2) == 0 and { 0, 30, 0 } or false })
			end

			if rnd(500) == 0 then
				at(f, { "set", "stagger", rnd(3) ~= 0 })
			end

			if rnd_added(140) == 0 then
				at(f, { "set", "sanctification", rnd_added(4) ~= 0 })
			end

			if rnd_added(60) == 0 then
				at(f, { "set", "sanctification_display", sanctification_modes[1 + rnd_added(#sanctification_modes)] })
			end

			if rnd_added(400) == 0 then
				at(f, { "set", "sanctification_color_option", sanctification_colors[1 + rnd_added(3)] })
			end

			if f == death then
				at(f, { "kill" })
			end

			if rnd_time(50) == 0 then
				local mode = added_modes[1 + rnd_time(#added_modes)]
				local event = { "set", mode[1], mode[2][1 + rnd_time(#mode[2])] }

				added_events[event] = true
				at(f, event)
			end

			-- 1/165 to 1/30 s, with UIThrottle-like 1/30 steps and 0.25-0.35 s hitches.
			local r = rnd(100)

			if r < 3 then
				dts[f] = 0.25 + rnd(101) / 1000
			elseif r < 25 then
				dts[f] = 1 / 30
			else
				dts[f] = 1 / 165 + rnd(1000) / 1000 * (1 / 30 - 1 / 165)
			end
		end

		list[#list + 1] = {
			name = "R fuzz",
			seed = seed,
			group = "R",
			options = {
				breed = Parity.BREEDS[breeds[1 + seed % #breeds]],
				settings = { stagger = seed % 2 == 0, post_kill_display_duration = seed % 3, dot_numbers_only = seed % 7 == 0 },
				features = { show_info_label = seed % 2 == 1, show_dps = seed % 5 == 0 },
				fake = { delay_keywords = seed % 4 == 0, variant = seed % 5 == 0 and "methods_only" or nil },
				bosses = seed % 2 == 0 and { { 305, 0 } } or nil,
				-- The marker's poll phase: one of the first 29 of the staggered schedule.
				phases = seed * 13 % 29,
			},
			frames = frames,
			dt = function(f)
				return dts[f]
			end,
			events = events,
			added_events = added_events,
		}
	end

	return list
end

Scenarios.lcg = lcg

-- Every fixed scenario (groups A to H).
function Scenarios.fixed(t)
	local list = {}

	for _, group in ipairs({ Scenarios.group_a(t), Scenarios.group_b(t), Scenarios.group_c(t), Scenarios.group_d(t),
		Scenarios.group_e(t), Scenarios.group_f(t), Scenarios.group_g(t), Scenarios.group_h(t) }) do
		for i = 1, #group do
			list[#list + 1] = group[i]
		end
	end

	return list
end

return Scenarios
