-- The DoT and debuff indicators' status engine: which indicators an enemy has, with which values,
-- and what each one shows (text, colour, icon, font size, alignment). It knows nothing of widgets or
-- markers. HealthbarsLayout.lua places the indicators in their slots, and a renderer writes them.
-- One file load is one engine, with its own settings resolution and caches, and mod:io_dofile runs
-- the file again on every call: so the mod loads it once (HealthbarsCore.lua) and hands that
-- instance to Path R.
--
-- It reads only Lua's built-ins and requires nothing; what it needs arrives through Status.init.
--
-- The indicators are data: one REGISTRY entry each, in placement order (the DoTs, then the
-- debuffs). An entry names the buff templates it reads (`sources`), the stat they carry, the rule
-- that combines them into a value, the text each display mode shows, its font and alignment rules
-- and its colour. Each source's value, stack cap and duration come from the game's BuffTemplates
-- when Status.init runs, combined per stat type as Buff._calculate_stat_buffs does (see
-- derive_source); a template or stat a game patch removes turns off only that source, with one log
-- line. Every rule keeps the 26.10.24 code's arithmetic and its order: Increased damage taken
-- counts each Enfeeble template, as the game does, and the sources increment 7 added come after the
-- older ones of their kind (an addition after the additions, a multiplier after the multipliers).
-- On 1.14.2 every value read is the double 26.10.24 wrote as a literal.
--
-- Use:
--   Status.init(deps)                     once, before anything else below
--   Status.refresh(revision, full_debug)  at the top of every update that polls or presents;
--                                         resolves the settings when the key changed (see there)
--   st = Status.new_state(breed, timer)   a target's state, a plain table its caller owns (a
--                                         marker, a boss bar's target, a pooled Path R entry)
--   Status.step(st, ext, unit, combo)     a due poll tick: poll, or clear when nothing is shown
--   Status.poll(st, ext, unit, combo)     one poll: returns true when the visibility signature
--                                         changed (the caller opens the visibility window)
--   Status.clear(st)                      the list empties, the signature stays
--   Status.warn_step(st, t)               right after a step or a poll, while Status.warn_within or
--                                         st.warned: which icons pulse because their effect is about
--                                         to end
--   Status.present(st, i)                 what entry i shows, in a shared scratch record
--   Status.mark_shown(st)                 the writer has written every active entry
--   Status.reset_state(st, breed, timer)  reuse a state for another target
--   Status.set_clock(fn)                  the gameplay clock Time (s) reads (Status.init's time)
--   Status.set_peer(name)                 "host" or "client": Time (s) by that peer's rules; nil:
--                                         by the buff extension's own (see the timer model)
--   Status.set_join_anchor(t)             a client's hot-join mark: the gameplay time of its game
--                                         session's first HUD (HealthbarsRuntime.lua), or false
--   Status.report_time(is_server)         the gameplay time for this frame's attack reports, or nil
--                                         while no timer needs them (HealthbarsRenewals.lua)
--
-- Polls never nest, and neither the providers nor the per-access fallbacks call back into the
-- engine, so the module's scratch arrays are shared by every poll. A poll creates no table, string
-- or closure once the string caches hold the values it shows; it stores no buff or extension.

local Status = {}

local bit_band = bit.band
local bit_bor = bit.bor
local bit_lshift = bit.lshift
local error = error
local math_ceil = math.ceil
local math_floor = math.floor
local math_huge = math.huge
local math_min = math.min
local math_pow = math.pow
local next = next
local pairs = pairs
local rawget = rawget
local string_format = string.format
local table_clear = table.clear
local table_sort = table.sort
local tostring = tostring
local type = type
-- The game has table.new (scripts/foundation/utilities/table.lua:16-21); an offline harness that
-- did not require it gets plain tables.
local table_new = table.new or function()
	return {}
end

-- Seconds between two polls of a target.
local POLL_INTERVAL = 0.1
-- At most this many buffs are read per poll; the list ends at its first nil.
local MAX_BUFFS = 512
local DEFAULT_FONT_SIZE = 14
-- A centred debuff text: 11 px, or 9 px with 4 characters or more ("100%").
local CENTER_FONT_SIZE = 11
local CENTER_FONT_SIZE_LONG = 9

-- Colours, ARGB. The engine hands these out and never writes them; neither may a caller.
local WHITE = { 255, 255, 255, 255 }
local YELLOW = { 255, 255, 255, 0 }
local ORANGE = { 255, 255, 165, 0 }
local RED = { 255, 255, 0, 0 }
local MAGENTA = { 255, 255, 0, 255 }
local STAGGER_BLUE = { 255, 95, 152, 180 }
local BY_STACKS_OF_8 = { by = "stacks", le = { 2, WHITE, 4, YELLOW, 6, ORANGE }, default = RED }

Status.POLL_INTERVAL = POLL_INTERVAL

-- A table unique to this load. States are stamped with it, so a caller can tell a state made by an
-- older load (a hot reload) and replace it.
local VERSION = {}

Status.VERSION = VERSION

-- ANY[combo]: whether any indicator is enabled in the categories of `combo`, for combo 0 to 3 =
-- (show_dots and 2 or 0) + (show_debuffs and 1 or 0). Filled in place by refresh.
--
-- The gate every caller inlines, so all of them tick alike: a state ticks (its timer runs and its
-- due ticks call Status.step) while
--   st.n > 0 or combo > 0 and (ANY[combo] or st.sig_n > 0)
-- that is, while it shows something, or something is enabled here, or its signature still holds
-- indicators to report as gone. A new state is created only when ANY[combo].
local ANY = { [0] = false, false, false, false }

Status.ANY = ANY

-- Counters for the benchmark harnesses (the in-game one reads them through HealthbarsCore.lua's
-- get_status) and the tests, over the life of this load:
--   polls            Status.poll calls
--   buffs_scanned    buffs read by those polls
--   fallbacks        reads that went through a getter because a raw field was missing
--   resolves         settings resolutions (refresh with a new key, or after the field check)
--   percent_formats  the two-number formats of the signature's percent guard (same_percent),
--                    which happen only when a percent changed by float noise
-- A poll adds to the first three once, at its end. resolves is also the boss bars' settings key
-- (HealthbarsCore.lua, Layout.apply_boss): nothing may set it back while states of this load exist.
local counters = { polls = 0, buffs_scanned = 0, fallbacks = 0, resolves = 0, percent_formats = 0 }

Status.counters = counters

-- ---------------------------------------------------------------------------
-- Registry
-- ---------------------------------------------------------------------------
--
-- Fields of an entry:
--   id          key into mod.textures (the icon); also the indicator's name in this file
--   category    "dot" or "debuff"
--   toggle      the setting that enables it (or the Psykhanium's full-debug display)
--   relevance   nil, "armoured" (Brittleness: armoured breeds only) or "malfunction_breeds"
--   rule        how its sources combine, see combine(): stacks, active, rending, strongest,
--               sources, product, compound, keyword, provider
--   stat        the stat the sources carry: its name (rending, strongest, sources, compound), or a
--               list of names (product: a template counts with the first of them it carries); none
--               for the other rules
--   sources     { template_name } each, nothing else: the value, the stack cap and the duration
--               (seconds, for Time (s)) are the template's own, read at Status.init.
--   keyword_group / keyword   the keyword rule's BuffSettings group (its group_to_keywords set)
--               or single keyword (BuffSettings.keywords); without it the entry is off
--   provider    the provider rule's deps.providers key
--   mode        { setting, default }: the display mode, which picks the text and whether the time
--               is read at a poll (the warning before an effect's end reads it in every mode)
--   text        mode -> text kind (stacks, none, percent, time, decimal); `_` for any other value
--   layout      { setting, default, center = mode }: the debuff's font and alignment (26.10.24's
--               DEBUFF_RULES); `center` is the mode that centres a small text
--   dot_display { setting, default }: a DoT whose mode "icon_only" keeps its icon with DoT numbers
--               only
--   always_icon a DoT that keeps its icon with DoT numbers only in every mode
--   color       a mod.colors key, a constant colour, or a ladder { by = "stacks" | "percent",
--               ge = { threshold, colour, ... } or le = { ... }, default =, bias = }
--   time        what Time (s) counts down for a buff rule (see the timer model): "window", the
--               soonest of its sources to expire, or "drain", until its last draining source has
--               lost its last stack. A mode whose text is time needs it (or the provider rule).
--   silent_at   { [template] = n }: the stack count from which some applier of that source renews
--               it without telling a client, below its stack cap (see the timer model); game data
--               from the appliers' code, not from BuffTemplates. Read for a window, and for a drain with
--               hits (HealthbarsRenewals.lua)
--   warn        true: its icon can pulse shortly before the effect ends (Status.warn_step): an effect that
--               loses everything at once, so its number doesn't tell. It needs a time
--   edge        true: its icon gets a thin dark edge (Status.EDGED, which HealthbarsLayout.lua's writers
--               read), for a thin icon that a bright background swallows
--   own_ticks   true: a drain that counts its window on a client to the copy's own next tick (see the
--               timer model); only for one whose source has no hits (HealthbarsRenewals.lua)
--   Rule parameters, display constants rather than template values: max_percent,
--   percent_per_stack, max_stacks (rending: Brittleness's stacks are its percent in units of
--   rending_debuff's 2.5 %); min_percent (product).
--
-- The modes and defaults are 26.10.24's, quirks included: Melee damage taken's text falls back to
-- "icon_text" and its layout to "icon_only" when the setting is unset; Chordclaw Bleed and
-- Warpfire have no dot_display, so DoT numbers only hides their icons in every mode.
local REGISTRY = {
	{ id = "bleed", category = "dot", toggle = "bleed", rule = "stacks", sources = { { "bleed" } },
		mode = { "bleed_display", "stacks" },
		text = { stacks = "stacks", icon_only = "none", time = "time", _ = "stacks" },
		dot_display = { "bleed_display", "stacks" }, time = "drain", color = "bleed" },
	{ id = "chordclaw_bleed", category = "dot", toggle = "chordclaw_bleed", rule = "stacks",
		sources = { { "bleed_long" } },
		mode = { "chordclaw_bleed_display", "stacks" }, text = { stacks = "stacks", time = "time", _ = "stacks" },
		time = "drain", color = "chordclaw_bleed" },
	-- Only flamer_assault: Sanctification (holy), Warpfire and Phosphor Burn share its burning
	-- keyword but are never Burn. The flamers renew it at their own maxima, Immortal Flame at 2 and
	-- the leftover live event's applier from 1 (action_shoot_flamer_gas.lua:79-82, 381-415;
	-- dauntless_buff_templates.lua:2577-2611; live_event_leftover_buff_templates.lua:102, 146-156), and
	-- a client's copy of another player's burn has no burning-duration multiplier
	-- (player_husk_buff_extension.lua:88-90): silent from 1 stack, so its Time (s) on a client is
	-- always counted from the hits it sees (HealthbarsRenewals.lua).
	{ id = "burn", category = "dot", toggle = "burn", rule = "stacks", sources = { { "flamer_assault" } },
		mode = { "burn_display", "stacks" },
		text = { stacks = "stacks", icon_only = "none", time = "time", _ = "stacks" },
		dot_display = { "burn_display", "stacks" }, time = "drain", silent_at = { flamer_assault = 1 },
		color = "burn" },
	{ id = "phosphor_burn", category = "dot", toggle = "phosphor_burn", rule = "active",
		sources = { { "phosphor_burn" } },
		mode = { "phosphor_burn_display", "icon_only" }, text = { icon_only = "none", time = "time", _ = "none" },
		dot_display = { "phosphor_burn_display", "icon_only" }, always_icon = true, time = "drain",
		warn = true, color = "phosphor_burn" },
	-- Sanctification: holy alone, never Burn although it carries the burning keyword. Its Time (s) is a
	-- drain like every DoT's: its window (1 s, times the burning-duration multiplier of the Sister who
	-- applied it), then one stack per 1 s interval (weapon_buff_templates.lua:3120-3144). As both are 1 s, a
	-- new one's first stack goes right at the window's end, so a client that counted a whole interval after
	-- it would show one second too many (own_ticks).
	{ id = "sanctification", category = "dot", toggle = "sanctification", rule = "stacks", sources = { { "holy" } },
		mode = { "sanctification_display", "stacks" },
		text = { stacks = "stacks", time = "time", icon_only = "none", _ = "stacks" },
		dot_display = { "sanctification_display", "stacks" }, time = "drain", own_ticks = true, edge = true,
		color = "sanctification" },
	-- Purgatus renews warp_fire at its own maximum and its blessings from 3 stacks
	-- (weapon_burninating_templates.lua:37-47; burninating_trait_templates.lua:31-46;
	-- base_weapon_trait_buff_templates.lua:2249-2304), and a client's copy of another player's has no
	-- burning-duration multiplier either: silent from 1 stack, as Burn.
	{ id = "warpfire", category = "dot", toggle = "warpfire", rule = "stacks", sources = { { "warp_fire" } },
		mode = { "warpfire_display", "stacks" }, text = { stacks = "stacks", time = "time", _ = "stacks" },
		time = "drain", silent_at = { warp_fire = 1 }, color = "warpfire" },
	-- exploding_toxin_interval_buff has no toxin keyword: only its name finds it. Its Time (s) runs
	-- until the last of its templates ends. Hive Scum's toxin spread renews neurotoxin_interval_buff3
	-- from 2 stacks (broker_buff_templates.lua:3026-3033, 3049-3072), and so does his toxin grenade's
	-- cloud at exactly 6, every 0.35 s (weapon_buff_templates.lua:1555-1593). No hit tells of either: a
	-- client's estimate, which counts from the stacks alone, is then up to its window, 2.6 s, too short.
	{ id = "toxin", category = "dot", toggle = "toxin", rule = "stacks",
		sources = { { "neurotoxin_interval_buff" }, { "neurotoxin_interval_buff2" }, { "neurotoxin_interval_buff3" },
			{ "exploding_toxin_interval_buff" } },
		mode = { "toxin_display", "stacks" },
		text = { stacks = "stacks", icon_only = "none", time = "time", _ = "stacks" },
		dot_display = { "toxin_display", "stacks" }, time = "drain", color = "toxin" },

	{ id = "stagger", category = "debuff", toggle = "stagger", rule = "provider", provider = "stagger",
		mode = { "stagger_display", "time" }, text = { icon_only = "none", time = "time", _ = "none" },
		layout = { "stagger_display", "time" }, color = STAGGER_BLUE },
	{ id = "brittleness", category = "debuff", toggle = "brittleness_indicator", relevance = "armoured",
		rule = "rending", stat = "rending_multiplier", max_percent = 100, percent_per_stack = 2.5, max_stacks = 40,
		sources = {
			{ "rending_debuff" }, { "rending_debuff_medium" }, { "rending_burn_debuff" }, { "phosphor_rending_debuff" },
			{ "shotgun_special_rending_debuff" }, { "saw_rending_debuff" },
			-- No duration (it lasts until the enemy dies): with only this one, Time (s) shows no number.
			{ "hordes_buff_grenade_explosion_applies_rending_debuff_effect" },
			-- Hive Scum's Crack Shot and Structural Damage; no talent tree of 1.14.2 places them.
			{ "broker_passive_ranged_apply_brittleness_stack" }, { "broker_passive_melee_apply_brittleness_stack" },
		},
		mode = { "brittleness_indicator_display", "icon_text" },
		text = { stacks = "decimal", icon_text = "percent", icon_only = "none", time = "time", _ = "none" },
		-- The combat sword p2's special applies rending_debuff_medium with a maximum of 1, renewing it
		-- at 1 stack without an RPC (weapon_buff_templates.lua:866-869; buff_utils.lua:48-86): from there
		-- a client counts from its hits.
		time = "window", silent_at = { rending_debuff_medium = 1 }, warn = true,
		layout = { "brittleness_indicator_display", "icon_text", center = "icon_text" },
		color = { by = "percent", ge = { 60, MAGENTA, 40, RED, 30, ORANGE, 20, YELLOW }, default = WHITE } },
	{ id = "damage_taken", category = "debuff", toggle = "damage_taken", rule = "product",
		stat = { "damage_taken_modifier", "damage_taken_multiplier" }, min_percent = 0.01,
		sources = {
			{ "ogryn_recieve_damage_taken_increase_debuff" }, { "increase_damage_taken" },
			{ "broker_passive_toxin_infected_enemies_take_increased_damage_debuff" },
			{ "hordes_buff_broker_flash_grenade_increase_damage_taken_effect" }, { "cryptic_servo_skull_debuff" },
			-- Mortis: +250 % until the enemy's next hit that isn't buff damage.
			{ "hordes_buff_increase_next_hit_damage" },
			{ "ogryn_taunt_increased_damage_taken_buff" }, { "adamant_drone_enemy_debuff" },
			{ "psyker_discharge_damage_debuff" }, { "zealot_bled_enemies_take_more_damage_effect" },
			{ "cryptic_overload_keystone_increase_damage_taken_debuff" }, { "veteran_improved_tag_debuff" },
			-- Enfeeble: each of its three templates multiplies, as the game does (x1.21 with two).
			{ "psyker_protectorate_spread_chain_lightning_interval_improved" },
			{ "psyker_protectorate_spread_charged_chain_lightning_interval_improved" },
			{ "psyker_heavy_swings_shock_improved" },
			-- Remote Detonation's shock, a clone of Enfeeble's (x1.10, 2 s).
			{ "adamant_whistle_electrocution" },
			-- Icon of Purity against monsters and captains: x1.15, or x1.30 within 10 m of the banner, by
			-- the template's own function; a client's copy has no source_unit, so it counts x1.15.
			{ "dauntless_ability_banner_vs_monsters_damage_taken_multiplier" },
		},
		mode = { "damage_taken_display", "icon_text" },
		text = { icon_text = "percent", icon_only = "none", _ = "none" },
		layout = { "damage_taken_display", "icon_text", center = "icon_text" },
		-- The bias absorbs float error: Soften Them Up alone is 14.999999999999991 %, yellow.
		color = { by = "percent", bias = 1e-6, ge = { 60, MAGENTA, 45, RED, 30, ORANGE, 15, YELLOW }, default = WHITE } },
	{ id = "melee_damage_taken", category = "debuff", toggle = "melee_damage_taken", rule = "sources",
		stat = "melee_damage_taken_modifier",
		sources = { { "ogryn_staggering_damage_taken_increase" }, { "adamant_staggering_enemies_take_more_damage" } },
		mode = { "melee_damage_taken_display", "icon_text" },
		text = { icon_text = "percent", icon_only = "none", _ = "none" },
		layout = { "melee_damage_taken_display", "icon_only", center = "icon_text" },
		color = { by = "stacks", ge = { 2, RED }, default = WHITE } },
	-- Its stat is a conditional one, counted while the enemy is staggered: the indicator shows it
	-- regardless, as 26.10.24 did. At 8 stacks a client counts it, and Thunderstrike, from the blessed
	-- weapons' hits (HealthbarsRenewals.lua).
	{ id = "skullcrusher", category = "debuff", toggle = "skullcrusher", rule = "strongest",
		stat = "damage_vs_staggered", sources = { { "increase_damage_received_while_staggered" } },
		mode = { "skullcrusher_display", "stacks" },
		text = { stacks = "stacks", percent = "percent", icon_only = "none", time = "time", _ = "stacks" },
		time = "window", warn = true, layout = { "skullcrusher_display", "stacks", center = "percent" },
		color = BY_STACKS_OF_8 },
	{ id = "thunderstrike", category = "debuff", toggle = "thunderstrike", rule = "strongest",
		stat = "impact_modifier", sources = { { "increase_impact_received_while_staggered" } },
		mode = { "thunderstrike_display", "stacks" },
		text = { stacks = "stacks", percent = "percent", icon_only = "none", time = "time", _ = "stacks" },
		time = "window", warn = true, layout = { "thunderstrike_display", "stacks", center = "percent" },
		color = BY_STACKS_OF_8 },
	{ id = "empyric_shock", category = "debuff", toggle = "empyric_shock", rule = "compound",
		stat = "warp_damage_taken_multiplier", sources = { { "psyker_force_staff_quick_attack_debuff" } },
		mode = { "empyric_shock_display", "stacks" },
		text = { stacks = "stacks", percent = "percent", time = "time", _ = "stacks" },
		time = "window", warn = true, layout = { "empyric_shock_display", "stacks", center = "percent" },
		color = { by = "stacks", le = { 2, WHITE, 3, YELLOW, 4, ORANGE }, default = RED } },
	-- The keyword rules read the extension's active keywords (constant, conditional and proc ones);
	-- the signature also names the first buff whose template has such a keyword.
	{ id = "electrocuted", category = "debuff", toggle = "electrocuted", rule = "keyword",
		keyword_group = "electrocuted", text = { _ = "none" }, color = "electrocuted" },
	{ id = "weapon_malfunction", category = "debuff", toggle = "weapon_malfunction", relevance = "malfunction_breeds",
		rule = "keyword", keyword = "weapon_malfunction", text = { _ = "none" }, color = "weapon_malfunction" },
}

Status.DEFAULT_REGISTRY = REGISTRY

-- Brittleness applies to these armour types: Flak, Carapace, Maniac, Unyielding.
local ARMOURED = { armored = true, super_armor = true, berserker = true, resistant = true }

-- The breeds whose guns Weapon Malfunction jams.
local MALFUNCTION_BREEDS = {
	chaos_ogryn_gunner = true,
	cultist_assault = true,
	cultist_flamer = true,
	cultist_gunner = true,
	cultist_shocktrooper = true,
	renegade_assault = true,
	renegade_flamer = true,
	renegade_flamer_mutator = true,
	renegade_gunner = true,
	renegade_netgunner = true,
	renegade_plasma_gunner = true,
	renegade_radio_operator = true,
	renegade_rifleman = true,
	renegade_shocktrooper = true,
	renegade_sniper = true,
}

local RULES = { stacks = 1, active = 2, rending = 3, strongest = 4, sources = 5, product = 6, compound = 7,
	keyword = 8, provider = 9 }
local R_STACKS, R_ACTIVE, R_RENDING, R_STRONGEST, R_SOURCES, R_PRODUCT, R_COMPOUND, R_KEYWORD = 1, 2, 3, 4, 5, 6, 7, 8
-- How a product source counts (derive_source): add (its value per capped stack, summed), mul (x its
-- value while present), pow (x its value to the power of its capped stacks), switch (x the value its
-- template's own function picks, read in each poll's scan, while present).
local OP_ADD, OP_MUL, OP_POW, OP_SWITCH = 1, 2, 3, 4
local TEXT_KINDS = { stacks = 1, none = 2, percent = 3, time = 4, decimal = 5 }
local K_STACKS, K_NONE, K_PERCENT, K_TIME = 1, 2, 3, 4
local C_MOD, C_CONST, C_LADDER = 1, 2, 3
local REL_NONE, REL_ARMOURED, REL_MALFUNCTION = 0, 1, 2
local RELEVANCES = { armoured = REL_ARMOURED, malfunction_breeds = REL_MALFUNCTION }

-- ---------------------------------------------------------------------------
-- Compiled tables (built by Status.init)
-- ---------------------------------------------------------------------------

local SETTING, MOD, LOG, STRICT

local COUNT, NUM_SOURCES, NUM_GROUPS = 0, 0, 0

-- Per entry.
local E_ID, IS_DOT, VALID, E_TOGGLE, E_RELEVANCE, E_RULE, E_FIRST, E_LAST = {}, {}, {}, {}, {}, {}, {}, {}
local E_MAX_PERCENT, E_PER_STACK, E_MAX_STACKS, E_MIN_PERCENT = {}, {}, {}, {}
-- The stats an entry's sources may carry (a list), and whether any of its sources counts.
local E_STATS, E_LIVE = {}, {}
local E_MODE_SETTING, E_MODE_DEFAULT, E_TEXT = {}, {}, {}
local E_LAYOUT_SETTING, E_LAYOUT_DEFAULT, E_LAYOUT_CENTER = {}, {}, {}
local E_DOT_SETTING, E_DOT_DEFAULT, E_ALWAYS_ICON = {}, {}, {}
local E_PROVIDER, KW_LIST, KW_N, KW_GROUP = {}, {}, {}, {}
local C_KIND, C_KEY, C_BY_PERCENT, C_BIAS, C_GE, C_STEPS, C_N, C_DEFAULT = {}, {}, {}, {}, {}, {}, {}, {}

-- Per source, from its template (derive_source): why it does not count (false: it counts), its op
-- (product), its percent per stack (rending, strongest, sources) or value per stack (product's add),
-- the base of a power (product's pow, compound), a multiplier (mul), the stacks counted at most, the
-- duration in seconds or false, and for a switch its values (a list, the template's tiers) and the
-- template's function that picks one (or false).
local S_ENTRY, S_NAME, S_OFF, S_OP, S_PER, S_BASE = {}, {}, {}, {}, {}, {}
local S_CAP, S_VALUE, S_DURATION, S_TIERS, S_SWITCH_FUNC = {}, {}, {}, {}, {}

-- Keyword groups (one per keyword entry): the keywords that count, and the bit of a template's
-- keyword mask.
local GROUP_LOOKUP, GROUP_BIT = {}, {}

-- Breed name -> relevance array (shared by every state of that breed), built on first use; and the
-- all-false array of a state without a breed.
local RELEVANCE = {}
local NO_RELEVANCE = {}

-- Template name -> mask of the keyword groups its constant keywords belong to, learnt once per
-- name from the template (static data).
local KW_MASK = {}

-- Poll scratch: a source or entry counts in a poll only when its stamp is that poll's generation,
-- so nothing is cleared between polls. S_TIER_NOW: a switch source's value, picked by the scan of the
-- poll that stamped it, or its first value (refresh, and with the field check's SWITCH_OFF). A timed
-- source's time is the timer model's (read_time).
local GEN = 0
local S_GEN, S_STACKS, S_TIER_NOW, E_HIT = {}, {}, {}, {}
local G_NAME = {}
local NEW_LIST, NEW_STACKS, NEW_PERCENT, NEW_TIME, NEW_NAME = {}, {}, {}, {}, {}

-- Resolved per (revision, full_debug) by Status.refresh.
local resolved_revision, resolved_full_debug
local ENABLED, MODE, TEXT_KIND, WANT_TIME, LAYOUT_MODE, CENTER, DOT_MODE = {}, {}, {}, {}, {}, {}, {}
-- What the scan reads of a source's buff besides its stacks: false (nothing), 1 (its time, for
-- Time (s) or the warning before an effect's end: read_time) or 2 (its switch's value). Literals, so the scan's test is one compare with a
-- constant.
local S_WANT = {}
-- Per combo 1 to 3: the enabled entries of its categories in registry order, the routes (template
-- name -> its first source among them, then ROUTE_NEXT[source] -> the next source with the same
-- name, or false), and whether a keyword entry is among them (the scan then names keyword buffs).
-- P_LIST[combo][1..P_N[combo]]: its provider entries (Stagger), in the same order, the only ones
-- a poll of an enemy with nothing on it can find (see poll).
local LIST, LIST_N, ROUTE, ROUTE_NEXT, WANT_NAMES = {}, {}, {}, {}, {}
local P_LIST, P_N = {}, {}
local ROUTE_TAIL = {}
local DOT_FONT, DEBUFF_FONT, NUMBERS_ONLY = DEFAULT_FONT_SIZE, DEFAULT_FONT_SIZE, false

-- The field check (check_extension, check_buff): whether it has looked at a buff extension and at
-- a buff in this load, and what it turned off because a field and its getter were both missing:
-- every buff rule (no buff list, buff name, template or stack count), the buff sources' Time (s)
-- (no duration progress), the keyword rules (no keywords) or the switch read (no template data or
-- context: a switch source then counts its first value).
local EXT_CHECKED, BUFF_CHECKED = false, false
local BUFFS_OFF, PROGRESS_OFF, KEYWORDS_OFF, SWITCH_OFF = false, false, false, false

-- String caches: each value's text is made once. Stacks reach about 124, seconds about 53 (a
-- Phosphor Burn lengthened by Mortis boons), percents 8,452 and Brittleness's decimal stacks are
-- multiples of 0.2 up to 40. INT_TEXT also holds an estimate's text ("~7", or "7" when the
-- player turned the "~" off) under its seconds as a negative key (-7).
local INT_TEXT, PERCENT_TEXT, DECIMAL_TEXT = {}, {}, {}

-- ---------------------------------------------------------------------------
-- Timer model
-- ---------------------------------------------------------------------------
--
-- What Time (s) counts down for a buff entry (the registry's `time`): whole seconds, rounded up,
-- until the effect ends. The game keeps a buff's time in gameplay time
-- (scripts/extension_systems/buff/buffs/buff.lua:29-62), and the HUD updates after the buffs in the
-- same frame (scripts/game_states/state_game.lua:383, 426-431), so a poll reads every buff as this
-- frame's update left it. Per source, with p its duration progress, D its duration() and n its
-- stacks (read_time reads p and D from the buff's fields where the game's methods return those):
-- * A window (an effect that expires whole): p x D. duration() is the template's duration plus
--   extra_duration (buff.lua:579-596), times an interval buff's burning-duration multiplier, fixed
--   from its owner's stat when the buff was made (interval_buff.lua:17-28, 50-54, 66-118). A buff
--   that starts in the future keeps p at 1 until then (buff.lua:57): a shotgun's special shell
--   starts its Brittleness up to 0.3 s late (action_shoot_pellets.lua:766), which reads that much
--   low for a moment. p is 0 with stacks left only in the frame at the window's end, before the
--   removal (buff.lua:57-61): no time then.
-- * A drain (a DoT whose template has interval_stack_removal): its window W = S + D (S its
--   _start_time) is followed by ticks, each in the first frame past _next_interval_t (N), which it
--   moves an interval I past its own frame, so every tick drifts by up to a frame; a tick after W
--   removes a stack in that frame (interval_buff.lua:30-48; buff_extension_base.lua:200-234). A
--   refresh moves S, never N. So the first stack goes at the first tick at or after W, T1 = N once
--   N >= W, else N + ceil((W - N) / I) x I, and every further stack an interval later: the time
--   left is max(T1 - t, 0.001) + (n - 1) x I at gameplay time t. Once the window is over it is
--   exact but for up to a frame per tick still to come; during the window the ticks still to come
--   before W drift as well, so the last stack can go up to an interval sooner or a few frames later.
-- * Paused: a template with conditional_infinite_duration_func moves its start while that holds and
--   sets _infinite_duration_enabled (buff.lua:36-50): the time is unknown.
-- * Without a duration (the Mortis grenade's Brittleness lasts until the enemy dies): no time.
-- An entry's time is its soonest window's (Brittleness's sources, as 26.10.24's), or a drain's last
-- source's: until its icon goes.
--
-- That is what the game that runs the mission knows (the Psykhanium, solo play). A client learns of
-- a buff only through RPCs: its copy starts when rpc_add_buff arrives, without the server's start
-- time or duration, a copy of another player's burn has no burning-duration multiplier, and the
-- server sends nothing when it renews a buff at its stack cap or when an applier at its own maximum
-- refreshes it (buff_extension_base.lua:614-651, 1468-1479; player_husk_buff_extension.lua:88-90;
-- buff_utils.lua:48-86). A client never removes a minion's stack itself; an expired copy stays until
-- the server's removal arrives (minion_buff_extension.lua:393-441). So a copy only ever runs
-- shorter than the server's buff, and its source's silent point K is the registry's silent_at, else
-- the template's stack cap (max_stacks_cap, or max_stacks):
-- * A hit: every attack is reported to every client, so a source with a slot in the states' hits
--   (HealthbarsRenewals.lua) is known at K too. Its window w counts from the later of the copy's start
--   and the last hit seen to renew it: max(p x D, hit + D - t). Below K the hits are not read, as every
--   renewal there is a stack gained, with its message; but when a window at K ends, each of its stacks
--   goes with a message of its own, so one that has run out counts from its hit below K too. A renewal
--   the client did not see makes w too short, a hit wrongly taken for one too long. Not seen: a report
--   lost or skipped, a renewal that no hit makes or that has no rule there, and every hit before the state
--   took them (Time (s) turned on or the mod enabled during a fight, a HUD built anew, a boss bar that
--   comes back); the next hit puts that right. Not while the player spectates: his HUD has the boss bars,
--   but not the element that reads the reports (HealthbarsRuntime.lua's validate), so there w counts from
--   the last stack gained alone.
-- * A removal: when a drain with a slot loses a stack, the server's window is over, so no hit before
--   renewed it: w is the copy's own p x D again, 0 but for late messages (a hot join's copy: 0). A hit
--   after it is noted, but counts only once the next removal is overdue
--   (st.hit_wait: an interval and REMOVAL_SLACK), as a hit below its applier's own maximum renews
--   nothing: of two flamers with maxima of 15 and 8 stacks the second one's hits would else move the
--   number up at each of them while the stacks above 8 burn off. A stack gained, or a new copy, ends
--   the wait: the copy's start has moved.
-- * A window: p x D below K, exact. At K w, an estimate, lasting at least p x D. Once it has run out: the
--   smallest time, of the same class, for RUN_OUT seconds, in which the server's removal arrives after a
--   normal end, then unknown, as a renewal went unseen.
-- * A drain: an estimate, w + n x I, up to an interval too long while the window runs: the first stack goes
--   at the server's first tick at or after its end, W. Without a slot (Bleed, Sanctification, the toxins) w
--   is p x D: a renewal is seen as a stack gained alone, and an unseen one hides at most the window, 4 s or
--   less. Once the window is over, n x I is what its stacks still need at least, so it holds there until the
--   next removal. But one stack alone needs nothing for certain, so the time of a source capped at 1 (Phosphor
--   Burn) turns unknown an interval and REMOVAL_SLACK after its window's end, in which its removal arrives
--   after a normal end, until a hit renews the window.
-- * A drain with own_ticks (Sanctification, whose window and interval are both 1 s): while its window runs,
--   the copy's own ticks stand in for the server's: max(T1 - t, 0.001) + (n - 1) x I as on a host, T1 from
--   the copy's N and W, both of which it has from its messages. The two sides' ticks start together, less the
--   latency, and drift apart by their frame times, the server's mostly later. So after some 20-30 s of hits
--   without a break the time is no nearer than w + n x I, and then mostly an interval too short. It is that, or
--   more, from the first hit on when the client's copy lacks its owner's multiplier (another player's: Mortis,
--   two live events), as its window then ends too soon. A copy that a hot join made has ticks of its own.
-- * Paused: unknown, on either peer.
-- * After a hot join: a client that joins a mission in progress gets every minion buff again, each
--   copy starting at its arrival (minion_buff_extension.lua:33-74; buff_extension_base.lua:
--   1481-1502), so a copy would count a full window from the join. Its game session's first HUD
--   (HealthbarsRuntime.lua: the player HUD; after a join while dead, hogtied or knocked down, the
--   spectator HUD of its own unit respawned hogtied; or the mod's enable, if later) marks the
--   gameplay time then (Status.set_join_anchor), and a copy whose _start_time is at most JOIN_GRACE
--   seconds after the mark is unknown until a replicated stack add moves its start (buff.lua:680-700) or
--   a hit renews it: its window then counts from that hit. Copies the client's own early hits made in
--   those seconds share the mark until then. A stack it loses after such a hit ends that window; before
--   one it stays unknown.
-- An entry's time is unknown if a source's is, as that one may end first (or, of a drain's, last). Else
-- it is the soonest exact window when it ends no later than the least every estimated source lasts (its
-- p x D), else the soonest of all, as an estimate; a drain entry's on a client the largest estimate.
--
-- Which rules: those Status.set_peer chose, else the buff extension's own _is_server
-- (buff_extension_base.lua:41-44; not a boolean: the client's, with one log line), read at each
-- poll's first timed source and never kept: one game load can host the Psykhanium and then join a
-- mission as a client.
--
-- Fallbacks, each with one log line and nothing else turned off: without duration() (and without
-- the fields read in its place), the template's duration; without _start_time or _next_interval_t,
-- a host's drain is the estimate p x D + n x I (the window, then an interval per stack). A host's
-- drain read without a clock (Status.set_clock, Status.init's time) is that estimate too. A client's
-- copy without _start_time or a clock counts no hit: w is p x D, and once that is over the time is
-- unknown. Without these or _next_interval_t it counts no tick of its own either (own_ticks), but
-- w + n x I, with no line.
--
-- st.time[i] holds the time with its class, so commit copies it as any value: false no time, true
-- unknown (text "?"), a positive number exact seconds, a negative number an estimate of -value
-- seconds (text "~7", or "7": TIMER.prefix). Every time the model gives is above 0 (a host's drain and a
-- client's own ticks at least 0.001 s), so no text is "0".
--
-- The model sits in a block, as the main chunk is close to Lua's 200 locals. A block's locals count
-- towards them while it runs, so it sits here, before most of the main chunk's are declared. Three
-- of its locals are the main chunk's, for the rest of the file: read_time (the scan's read of a
-- timed source), combine_time (an entry's time) and TIMER (the cold helpers: init, settings,
-- tooling).

local read_time, combine_time, TIMER

do
	-- Seconds beyond an interval in which a client still expects a drain's next removal: latency jitter.
	local REMOVAL_SLACK = 0.4
	-- Seconds a client's window that has run out is still about to end (see above): the jitter between
	-- the buff messages, and an applier's start up to 0.3 s ahead (action_shoot_pellets.lua:766).
	local RUN_OUT = 0.6
	-- Seconds before a window's end at which a client's copy's own tick still counts as the one that takes the
	-- first stack (own_ticks), for a window that ends with a tick. The stacks of one hit come as one message
	-- each (buff_extension_base.lua:462-466; minion_buff_extension.lua:266-283, 403-417): a copy ticks from the
	-- first one's arrival and its window counts from the last one's, which can be a frame later, and arrivals
	-- count in fixed steps of 1/52 s (buff_extension_base.lua:1468-1471; default_game_parameters.lua:17).
	local TICK_SLACK = 0.05
	-- Per entry, from the registry (TIMER.entry): its kind of time (0 none, 1 window, 2 drain) and its
	-- silent_at map or false, and whether a client counts it by its copy's own ticks.
	local E_TIME_KIND, E_SILENT_AT, E_OWN_TICKS = {}, {}, {}
	-- Per entry (TIMER.size): its source when it is the entry's only one and gives a time, else false.
	local E_SOLO = {}
	-- Per entry, from the registry (TIMER.entry), whether its icon can pulse before the effect ends, and
	-- the W_N entries that can (TIMER.size): those of them with a time.
	local E_WARN, W_LIST, W_N = {}, {}, 0
	-- Per source, from its template (TIMER.source): what its time is (0 none: no duration, or a
	-- source of a drain entry that does not drain; 1 window; 2 drain), its interval (seconds, the mean
	-- of a {min, max} pair; false without one), whether it can pause, and its silent point K.
	local S_KIND, S_INTERVAL, S_PAUSE, S_SILENT = {}, {}, {}, {}
	-- Per source (TIMER.source): its slot in the states' hits (HealthbarsRenewals.lua), or false, and how
	-- long after its window's end a client still expects its removal (seconds), or false for a drain of
	-- several stacks, which still needs its intervals; and whether a client counts it by its copy's own ticks
	-- (a drain of an entry with own_ticks).
	local S_SLOT, S_RUN_OUT, S_OWN_TICKS = {}, {}, {}
	-- Per source, from its template (TIMER.source): how read_time reads its buff's progress and
	-- duration (see read_time). S_RAWP: true when Buff.duration_progress returns _duration_progress
	-- unchanged. S_INLINE: 1 (Buff) or 2 (IntervalBuff) when duration() is the template's duration
	-- plus extra_duration (times the burning-duration multiplier, for 2), false to call the method.
	local S_RAWP, S_INLINE = {}, {}
	-- Per source, written by read_time in each poll that stamps it: its seconds, the least an estimated
	-- window lasts (its floor), and their class (0 none, 1 exact, 2 estimate, 3 unknown). TIMER.size fills
	-- them, so a poll grows no table.
	local S_LEFT, S_FLOOR, S_Q = {}, {}, {}
	-- The generation of the last poll that read a timed source, whether it read by the host's rules, and
	-- its gameplay time (nil: not read yet; false: no clock).
	local T_GEN, T_SERVER, T_NOW = 0, false, nil
	-- The gameplay clock (a function, or nil) and the peer Status.set_peer chose (nil, "host" or
	-- "client"); Status.init keeps both. The hot-join mark: false, or the last gameplay time at which a
	-- client's copy may still have come with a join (Status.set_join_anchor); Status.init keeps it too.
	local CLOCK, PEER, JOIN_UNTIL = nil, nil, false
	-- Seconds after a client's mark in which a copy still counts as a hot join's.
	local JOIN_GRACE = 2
	-- Whether a time that is wanted now, for Time (s) or the warning before an effect's end, counts from hits
	-- (TIMER.resolve).
	local HITS_WANTED = false

	local function report(message)
		if LOG then
			LOG(message)
		end
	end

	TIMER = {
		-- What the timer's own field check found in this load, each reported once (Status.field_check):
		-- a buff without duration(), a host's drain without _start_time or _next_interval_t, and a buff
		-- extension whose _is_server is not a boolean.
		duration_fallback = false,
		ticks_off = false,
		peer_unknown = false,
		-- The sources with hits: their slots by template and their number (Status.init's deps.renewals).
		slot_of = {},
		slots = 0,
		-- What an estimate's text starts with: "~", or "" when the player turned it off (TIMER.resolve).
		prefix = "~",
	}

	-- The gameplay time of this poll, read once: false without a clock.
	local function poll_time()
		local now = T_NOW

		if now == nil then
			local clock = CLOCK

			now = clock and clock() or false
			T_NOW = now
		end

		return now
	end

	-- Source s of the scan of poll `gen`: its buff `buff` with `stacks` stacks, in extension `ext`,
	-- for state `st`. Writes S_Q[s], S_LEFT[s] and S_FLOOR[s] (see above). Returns 1 when it read the
	-- progress from the raw field for want of the method, which the poll counts as a fallback, as it
	-- did before the model, else 0.
	--
	-- The progress and the duration come from the buff's fields as the game's methods compute them,
	-- where they do for the template (TIMER.source; pinned by test_audit.lua): a Buff's or an
	-- IntervalBuff's duration_progress() is _duration_progress unless the template has duration_func
	-- or inverse_duration_progress (buff.lua:637-648); Buff.duration() is the template's duration plus
	-- _template_data.extra_duration unless it has duration_per_stack (buff.lua:579-596), and
	-- IntervalBuff.duration() that times _duration_bonus_multiplier (interval_buff.lua:50-54). The
	-- template's duration is the one Status.init read. Any other class, and any field missing, takes
	-- the method; without one, the fallbacks above.
	function read_time(st, ext, buff, s, stacks, gen)
		if T_GEN ~= gen then
			T_GEN, T_NOW = gen, nil

			local peer = PEER

			if peer then
				T_SERVER = peer == "host"
			else
				local is_server = ext._is_server

				T_SERVER = is_server == true

				if is_server ~= true and is_server ~= false and not TIMER.peer_unknown then
					TIMER.peer_unknown = true
					report("Healthbars: the buff extension has no _is_server; Time (s) of the DoT and debuff indicators " ..
						"follows a client's rules")
				end
			end
		end

		local fallbacks, progress = 0, nil

		if S_RAWP[s] then
			progress = buff._duration_progress
		end

		if progress == nil then
			local method = buff.duration_progress

			-- The method first, as proc buffs override it.
			if method ~= nil then
				progress = method(buff)
			else
				progress = buff._duration_progress
				fallbacks = 1
			end
		end

		progress = progress or 0

		if S_PAUSE[s] and buff._infinite_duration_enabled == true then
			S_Q[s] = 3

			return fallbacks
		end

		local duration = nil
		local inline = S_INLINE[s]

		if inline then
			local data = buff._template_data

			-- Buff.duration's sum, then IntervalBuff.duration's product, in their order.
			if data then
				duration = S_DURATION[s]

				local extra = data.extra_duration

				if extra then
					duration = duration + extra
				end

				if inline == 2 then
					local multiplier = buff._duration_bonus_multiplier

					duration = multiplier and duration * multiplier or nil
				end
			end
		end

		if duration == nil then
			local method = buff.duration

			if method then
				duration = method(buff)
			else
				duration = S_DURATION[s]

				if not TIMER.duration_fallback then
					TIMER.duration_fallback = true
					report("Healthbars: the buff has no duration(); Time (s) of the DoT and debuff indicators counts the " ..
						"templates' durations")
				end
			end
		end

		if not T_SERVER then
			-- A client's copy (see above): its window, and the least the source lasts.
			local window = progress * duration
			local least = window
			local slot, silent, join = S_SLOT[s], stacks >= S_SILENT[s], JOIN_UNTIL
			local kind, start = S_KIND[s], buff._start_time
			-- Whether it came with a hot join, and the hit its window counts from (or false).
			local joined, hit = join and start and start <= join, false
			-- Until when a removal keeps the hits after it from counting, or false.
			local wait = false

			if slot then
				-- What changed since the last poll: another start is a new copy or a stack gained, fewer
				-- stacks a removal.
				local seen_n, seen_start, hit_wait = st.seen_n, st.seen_start, st.hit_wait

				if start ~= seen_start[slot] then
					seen_start[slot], hit_wait[slot] = start or false, false
				elseif stacks < seen_n[slot] and kind == 2 then
					local hits, now = st.hits, poll_time()

					-- A hit seen before: the window it began ended at the latest now.
					hits[slot] = hits[slot] and now and now - duration or false
					hit_wait[slot] = now and now + S_INTERVAL[s] + REMOVAL_SLACK or false
				end

				seen_n[slot], wait = stacks, hit_wait[slot]
			end

			-- Below K only a window that has run out needs its hit, as its removals come one by one. A hit just
			-- after the start is the stack's own, read later than its message: it tells of no renewal, so an exact
			-- window stays one (below). A drain's hit there always is such a one.
			if slot and (silent or joined or window <= 0 and kind == 1) then
				hit = st.hits[slot]

				if hit then
					local now = poll_time()

					if not now or not (joined or start and hit > start) then
						hit = false
					elseif not wait or now >= wait then
						window = hit + duration - now
					elseif joined then
						window = 0
					else
						hit = false
					end
				end
			end

			if joined then
				if not hit then
					S_Q[s] = 3

					return fallbacks
				end

				least = 0
			end

			if window <= 0 then
				-- Over: for how long, where the removal should have arrived.
				local run_out = S_RUN_OUT[s]

				if run_out then
					local now = not hit and start and poll_time()
					local ago = hit and -window or now and now - (start + duration) or math_huge

					if ago > run_out then
						S_Q[s] = 3

						return fallbacks
					end
				end

				window, least = kind == 1 and 0.001 or 0, 0
			end

			if kind == 2 then
				local interval = S_INTERVAL[s]
				local left = window + stacks * interval

				if window > 0 and S_OWN_TICKS[s] then
					-- By the copy's own ticks while its window runs (see above).
					local first, now = buff._next_interval_t, poll_time()
					-- An owner's multiplier can end the window between two ticks: then none is near its end.
					local slack = duration % interval == 0 and TICK_SLACK or 0

					if window <= slack then
						-- Its last moment, whose tick may have fired already: as once it is over.
						left = stacks * interval
					elseif first and start and now then
						local window_end = start + duration - slack

						if first < window_end then
							first = first + math_ceil((window_end - first) / interval) * interval
						end

						left = first - now

						-- At least 0.001 s, as a stack is left.
						if left < 0.001 then
							left = 0.001
						end

						left = left + (stacks - 1) * interval
					end
				end

				S_Q[s], S_LEFT[s] = 2, left
			elseif silent or joined or hit and hit - start > REMOVAL_SLACK then
				S_Q[s], S_LEFT[s], S_FLOOR[s] = 2, window, least
			else
				S_Q[s], S_LEFT[s] = 1, window
			end

			return fallbacks
		end

		if S_KIND[s] == 1 then
			if progress > 0 then
				S_Q[s], S_LEFT[s] = 1, progress * duration
			else
				S_Q[s] = 0
			end

			return fallbacks
		end

		local interval = S_INTERVAL[s]
		local start, next_t = buff._start_time, buff._next_interval_t
		local now = poll_time()

		if now and start and next_t then
			local window_end = start + duration
			local first = next_t

			if next_t < window_end then
				first = next_t + math_ceil((window_end - next_t) / interval) * interval
			end

			local left = first - now

			-- At least 0.001 s, as a stack is left.
			if left < 0.001 then
				left = 0.001
			end

			S_Q[s], S_LEFT[s] = 1, left + (stacks - 1) * interval
		else
			if not (start and next_t) and not TIMER.ticks_off then
				TIMER.ticks_off = true
				report("Healthbars: the buff has no _start_time or _next_interval_t; Time (s) of the DoT indicators " ..
					"shows an estimate")
			end

			S_Q[s], S_LEFT[s] = 2, progress * duration + stacks * interval
		end

		return fallbacks
	end

	-- Entry i's time in poll `gen`, encoded for st.time, from the sources read_time read in it: a
	-- drain entry's last (unknown if a source is, an estimate if one is), else the soonest window (see
	-- above: exact, an estimate, or unknown when an unknown source may end first). An entry with one
	-- timed source (E_SOLO) takes a short path: its loop for that source alone, with the loop's tests as
	-- they are (NaN and infinity alike).
	function combine_time(i, gen)
		if T_GEN ~= gen then
			-- No timed source was read in this poll.
			return false
		end

		local s_kind, s_gen, s_stacks, s_q, s_left = S_KIND, S_GEN, S_STACKS, S_Q, S_LEFT
		local solo = E_SOLO[i]

		if E_TIME_KIND[i] == 2 then
			if solo then
				if s_gen[solo] ~= gen or not (s_stacks[solo] > 0) then
					return false
				end

				local q = s_q[solo]

				if q == 3 then
					return true
				elseif q > 0 then
					local left = s_left[solo]

					if left > 0 then
						return q == 2 and -left or left
					end
				end

				return false
			end

			local best, estimate = 0, false

			for s = E_FIRST[i], E_LAST[i] do
				if s_kind[s] > 0 and s_gen[s] == gen and s_stacks[s] > 0 then
					local q = s_q[s]

					if q == 3 then
						return true
					elseif q > 0 then
						local left = s_left[s]

						if left > best then
							best = left
						end

						if q == 2 then
							estimate = true
						end
					end
				end
			end

			if best == 0 then
				return false
			end

			return estimate and -best or best
		end

		-- One source has one class, so no floor needs comparing.
		if solo then
			if s_gen[solo] ~= gen or not (s_stacks[solo] > 0) then
				return false
			end

			local q = s_q[solo]

			if q == 1 or q == 2 then
				local left = s_left[solo]

				if left < math_huge then
					return q == 2 and -left or left
				end
			elseif q == 3 then
				return true
			end

			return false
		end

		-- The soonest exact window and the soonest estimate, and the least the estimated sources last.
		local best, soonest, least = math_huge, math_huge, math_huge
		local s_floor = S_FLOOR

		for s = E_FIRST[i], E_LAST[i] do
			if s_kind[s] > 0 and s_gen[s] == gen and s_stacks[s] > 0 then
				local q = s_q[s]

				if q == 1 then
					local left = s_left[s]

					if left < best then
						best = left
					end
				elseif q == 3 then
					return true
				elseif q == 2 then
					local left, own = s_left[s], s_floor[s]

					if left < soonest then
						soonest = left
					end

					if own < least then
						least = own
					end
				end
			end
		end

		-- A copy runs shorter than the server's buff, so an estimated window lasts at least its floor: the
		-- soonest exact one is the entry's when it ends no later than all of these.
		if best ~= math_huge and best <= least then
			return best
		end

		-- Else the soonest of all is only an estimate, also when it is an exact one: an estimated source may
		-- end before it.
		if best < soonest then
			soonest = best
		end

		return soonest ~= math_huge and -soonest
	end

	-- Entry i's kind of time and silent points (compile_entry).
	function TIMER.entry(i, entry, valid)
		local time = valid and entry.time

		E_TIME_KIND[i] = time == "window" and 1 or time == "drain" and 2 or 0
		E_SILENT_AT[i] = valid and entry.silent_at or false
		E_OWN_TICKS[i] = valid and entry.own_ticks == true
		E_WARN[i] = valid and entry.warn == true
	end

	-- Source s of entry i, its template `template` (nil for a source that does not count), after
	-- its duration (compile_sources). A drain entry's source that does not drain gives no time, with
	-- one log line.
	function TIMER.source(s, i, name, template)
		local interval = template and template.interval
		local duration = template and S_DURATION[s]
		local kind = duration and E_TIME_KIND[i] or 0

		if type(interval) == "table" then
			-- A {min, max} pair (interval_buff.lua:7-15), which no tracked drain has: its mean.
			if kind == 2 then
				report(string_format("Healthbars: %s's interval is a range; Time (s) of the status indicator %s counts " ..
					"its mean", name, E_ID[i]))
			end

			interval = (interval[1] + interval[2]) * 0.5
		end

		if type(interval) ~= "number" or interval <= 0 then
			interval = false
		end

		local drain = duration and interval ~= false and template.interval_stack_removal == true or false

		if kind == 2 and not drain then
			kind = 0
			report(string_format("Healthbars: the status indicator %s shows no Time (s) for %s: it does not lose a " ..
				"stack per interval", E_ID[i], name))
		end

		local silent_at = E_SILENT_AT[i]

		S_KIND[s], S_INTERVAL[s] = kind, interval
		-- BuffClasses gives class_name "buff" the class Buff and "interval_buff" IntervalBuff
		-- (buff_classes.lua; buff_extension_base.lua:520-521); IntervalBuff keeps Buff's
		-- duration_progress, and only other classes (proc buffs, the veteran's stealth bonuses)
		-- override it or duration().
		local class_name = template and template.class_name
		local own = class_name == "buff" or class_name == "interval_buff"

		S_RAWP[s] = own and not template.duration_func and not template.inverse_duration_progress
		S_INLINE[s] = own and duration and not template.duration_per_stack and (class_name == "buff" and 1 or 2) or
			false
		S_PAUSE[s] = template ~= nil and template.conditional_infinite_duration_func ~= nil
		-- Its silent point K: the registry's, else the stack cap (an application at the cap renews the
		-- buff without a message; BuffTemplates gives every template with max_stacks a max_stacks_cap,
		-- buff_templates.lua:15-17).
		local cap = template ~= nil and (template.max_stacks_cap or template.max_stacks) or false

		S_SILENT[s] = template ~= nil and silent_at and silent_at[name] or cap
		S_SLOT[s] = kind > 0 and TIMER.slot_of[name] or false
		S_RUN_OUT[s] = kind == 1 and RUN_OUT or kind == 2 and cap == 1 and interval + REMOVAL_SLACK
		S_OWN_TICKS[s] = kind == 2 and E_OWN_TICKS[i]
	end

	-- Sizes the per-poll arrays for `sources` sources, resets the field check's flags (a new
	-- compile, from Status.init) and finds each entry's only timed source (E_SOLO) and the entries whose
	-- icon can pulse (W_LIST).
	function TIMER.size(sources)
		local left, floor, q = table_new(sources, 0), table_new(sources, 0), table_new(sources, 0)

		for s = 1, sources do
			left[s], floor[s], q[s] = 0, 0, 0
		end

		S_LEFT, S_FLOOR, S_Q = left, floor, q
		T_GEN, T_NOW = 0, nil
		TIMER.duration_fallback, TIMER.ticks_off, TIMER.peer_unknown = false, false, false

		W_N = 0

		for i = 1, COUNT do
			local first = E_FIRST[i]

			E_SOLO[i] = first == E_LAST[i] and S_KIND[first] > 0 and first or false

			if E_WARN[i] and E_TIME_KIND[i] > 0 then
				W_N = W_N + 1
				W_LIST[W_N] = i
			end
		end
	end

	-- What Time (s) reads per entry and source (Status.refresh): WANT_TIME[i] while entry i shows its
	-- time (26.10.24 computed it only then; without duration progress, the field check, a buff entry's
	-- time is unknown, so it shows none), and S_WANT, for every source: 2 for a switch (its value,
	-- unless the field check found no template data or context; a switch starts at its first value,
	-- what a client counts), 1 for a timed source of such an entry, else false. The product rule has
	-- no Time (s) (check_entry), so a switch source never needs both. And whether hits renew an enabled
	-- one of the timed sources (Status.report_time), and what an estimate's text starts with. With the
	-- setting Warn before effects end on, the effects it is for have their time read in every display mode;
	-- their texts stay (text_of reads the time for Time (s) alone).
	function TIMER.resolve()
		local prefix = SETTING("show_time_estimate_symbol") == false and "" or "~"

		-- The cached estimates start with the old one, so a change makes INT_TEXT's texts anew.
		if prefix ~= TIMER.prefix then
			TIMER.prefix = prefix
			table_clear(INT_TEXT)
		end

		HITS_WANTED = false

		for i = 1, COUNT do
			WANT_TIME[i] = TEXT_KIND[i] == K_TIME and not (PROGRESS_OFF and E_RULE[i] < R_KEYWORD)
		end

		-- Checked, as a number compares with the times at every poll: a settings file edited by hand may hold
		-- anything.
		local seconds = SETTING("expiry_warning_seconds")
		local within = SETTING("expiry_warning") == true and (type(seconds) == "number" and seconds or 2)

		Status.warn_within = within

		if within and not PROGRESS_OFF then
			for k = 1, W_N do
				local i = W_LIST[k]

				if ENABLED[i] then
					WANT_TIME[i] = true
				end
			end
		end

		for s = 1, NUM_SOURCES do
			if S_OP[s] == OP_SWITCH then
				S_WANT[s] = not SWITCH_OFF and 2 or false
				S_TIER_NOW[s] = S_TIERS[s][1]
			else
				local i = S_ENTRY[s]
				local want = WANT_TIME[i] and S_KIND[s] > 0 and 1 or false

				S_WANT[s] = want

				if want and S_SLOT[s] and ENABLED[i] then
					HITS_WANTED = true
				end
			end
		end
	end

	-- Whether at least half of what entry i (Brittleness) shows goes within `within` seconds, from the
	-- sources of the last poll: its time is that of the source that ends first, which may hold next to
	-- nothing of the percentage (one stack of a flamer's beside a hammer's 40 %), or a small part of it for
	-- good (the Mortis grenade's has no end).
	local function half_ends(i, within)
		local gen = T_GEN
		local stays, all = 0, 0

		for s = E_FIRST[i], E_LAST[i] do
			if S_GEN[s] == gen then
				local stacks = S_STACKS[s]

				if stacks > 0 then
					local cap = S_CAP[s]
					local percent = (stacks > cap and cap or stacks) * S_PER[s]

					all = all + percent

					-- A timed source without a time (S_Q 0) is in its last frame.
					if not (S_KIND[s] > 0 and (S_Q[s] == 0 or S_LEFT[s] <= within)) then
						stays = stays + percent
					end
				end
			end
		end

		local most = E_MAX_PERCENT[i]

		return math_min(stays, most) * 2 <= math_min(all, most)
	end

	-- The warning before an effect's end (the setting Warn before effects end): from when each effect it is
	-- for has at most Status.warn_within seconds left (and Brittleness from several sources at least half of
	-- its percentage to lose with it, half_ends), st.warn[i] holds `t`, the HUD's time then, from which
	-- the renderers count its icon's pulse (HealthbarsLayout.lua's Layout.pulse); else false. A client's
	-- estimates count; an unknown time (true) or none (false) never does. A change marks the slots to be
	-- written again, but opens no visibility window. st.warned: whether any is on.
	--
	-- A step of its own, so that a poll costs nothing more with the setting off. Call it right after the
	-- poll or the clear of this state (it reads the sources of the last poll), while Status.warn_within is a
	-- number or st.warned is true, which the setting turned off leaves until this call.
	function Status.warn_step(st, t)
		-- Most enemies: nothing on them, and no warning to end.
		if st.n == 0 and not st.warned then
			return
		end

		local within = Status.warn_within
		local warn, on, time = st.warn, st.on, st.time
		local active = within and st.n > 0
		local warned = false

		for k = 1, W_N do
			local i = W_LIST[k]
			local left = active and on[i] and time[i]

			if left and left ~= true and left <= within and left >= -within and (E_SOLO[i] or half_ends(i, within)) then
				warned = true

				if not warn[i] then
					warn[i] = t
					st.dirty = true
				end
			elseif warn[i] then
				warn[i] = false
				st.dirty = true
			end
		end

		st.warned = warned
	end

	-- Source s's timing into `out` (Status.source_values): kind ("window", "drain" or false), the
	-- interval, whether it can pause, and its silent point.
	function TIMER.values(s, out)
		local kind = S_KIND[s]

		out.kind = kind == 1 and "window" or kind == 2 and "drain" or false
		out.interval, out.pause, out.silent = S_INTERVAL[s], S_PAUSE[s], S_SILENT[s]
	end

	-- The gameplay clock (a function returning the gameplay time, or nil), read by a host's drain (an
	-- estimate without it), by a client's copy with a hit, with its window over or with own_ticks, and by
	-- Status.report_time (no hit counts without it). Status.init sets it from deps.time when that is
	-- given and keeps it otherwise, so a caller without one (the tests' frozen marker files) can set it
	-- before or after its init.
	function Status.set_clock(clock)
		CLOCK = clock or nil
	end

	-- Whose rules Time (s) follows: "host" or "client", or nil for each buff extension's own
	-- (_is_server). A switch for the tests and the in-game harness, like Status.set_schedule: never
	-- saved, and a reload of the mod resets it. Returns false for any other name, which is ignored.
	function Status.set_peer(name)
		if name ~= nil and name ~= "host" and name ~= "client" then
			return false
		end

		PEER = name

		return true
	end

	-- For the reader of the game's attack reports (HealthbarsRecords.lua's ring poll), once per frame
	-- with new reports: the gameplay time now while a timer counts from hits (HealthbarsRenewals.lua's
	-- note takes them), else nil. A host needs none: its buffs hold every start. `is_server`: whether
	-- this peer is the host, unless Status.set_peer chose.
	function Status.report_time(is_server)
		if HITS_WANTED and (PEER or is_server and "host" or "client") == "client" and CLOCK then
			return CLOCK()
		end

		return nil
	end

	-- A client's hot-join mark (see above): `t` the gameplay time of its game session's first HUD,
	-- after which copies still count as a hot join's for JOIN_GRACE seconds, or false (a host, a new
	-- session not yet marked). HealthbarsRuntime.lua sets it at every bind and at every HUD's
	-- creation; nothing saves it.
	function Status.set_join_anchor(t)
		JOIN_UNTIL = type(t) == "number" and t + JOIN_GRACE or false
	end
end

-- ---------------------------------------------------------------------------
-- Init and validation
-- ---------------------------------------------------------------------------

local function filled(n, value)
	local array = table_new(n, 0)

	for i = 1, n do
		array[i] = value
	end

	return array
end

local function new_array()
	return filled(COUNT, false)
end

-- The keywords that make a keyword entry active, as a set, or nil: the game's set for the entry's
-- group, or its single keyword. A patch without them turns the entry off (check_entry).
local function keyword_lookup(entry, buff_settings)
	if entry.keyword_group then
		local groups = buff_settings and buff_settings.group_keywords
		local group = groups and rawget(groups, entry.keyword_group)
		local to_keywords = buff_settings and buff_settings.group_to_keywords

		return group and to_keywords and to_keywords[group] or nil
	end

	local keywords = buff_settings and buff_settings.keywords
	local keyword = keywords and entry.keyword and rawget(keywords, entry.keyword)

	return keyword and { [keyword] = true } or nil
end

local function is_color(value)
	return type(value) == "table" and type(value[1]) == "number" and type(value[2]) == "number" and
		type(value[3]) == "number" and type(value[4]) == "number"
end

-- Why `entry` cannot be compiled, or nil.
local function check_entry(entry, ids, providers, buff_settings)
	if type(entry) ~= "table" then
		return "not a table"
	end

	local id = entry.id

	if type(id) ~= "string" then
		return "no id"
	elseif ids[id] then
		return "a second entry with id " .. id
	elseif entry.category ~= "dot" and entry.category ~= "debuff" then
		return "category is not dot or debuff"
	elseif type(entry.toggle) ~= "string" then
		return "no toggle setting"
	elseif entry.relevance ~= nil and not RELEVANCES[entry.relevance] then
		return "unknown relevance " .. tostring(entry.relevance)
	end

	local rule = RULES[entry.rule]

	if not rule then
		return "unknown rule " .. tostring(entry.rule)
	end

	local text = entry.text

	if type(text) ~= "table" or text._ == nil then
		return "text has no _ (the kind for any other mode)"
	end

	for mode, kind in pairs(text) do
		if not TEXT_KINDS[kind] then
			return "unknown text kind " .. tostring(kind) .. " for mode " .. tostring(mode)
		end
	end

	for _, field in pairs({ "mode", "dot_display", "layout" }) do
		local value = entry[field]

		if value ~= nil and (type(value) ~= "table" or type(value[1]) ~= "string" or value[2] == nil) then
			return field .. " is not { setting, default }"
		end
	end

	local color = entry.color

	if type(color) == "table" and not is_color(color) then
		local steps = color.ge or color.le

		if (color.by ~= "stacks" and color.by ~= "percent") or type(steps) ~= "table" or #steps == 0 or
			#steps % 2 ~= 0 or not is_color(color.default) or (color.bias ~= nil and type(color.bias) ~= "number") then
			return "colour ladder needs by, ge or le with threshold/colour pairs, and a default"
		end

		for k = 1, #steps, 2 do
			if type(steps[k]) ~= "number" or not is_color(steps[k + 1]) then
				return "colour ladder step " .. (k + 1) / 2 .. " is not a threshold and a colour"
			end
		end
	elseif type(color) ~= "string" and not is_color(color) then
		return "colour is not a mod.colors key, a colour or a ladder"
	end

	local time = entry.time

	if time ~= nil and time ~= "window" and time ~= "drain" then
		return "time must be \"window\" or \"drain\""
	elseif time ~= nil and rule >= R_KEYWORD then
		return "only a buff rule has a time (the timer model's)"
	elseif entry.silent_at ~= nil and (rule >= R_KEYWORD or type(entry.silent_at) ~= "table") then
		return "silent_at is a buff rule's map of its sources to stack counts"
	end

	-- The mode that shows Time (s), if any: a buff rule's needs a `time` (the timer model has no
	-- other), a provider's comes from its provider, and the keyword rules have none.
	local time_mode = nil

	for mode, kind in pairs(text) do
		if kind == "time" then
			time_mode = mode
		end
	end

	if rule == R_KEYWORD then
		local lookup = keyword_lookup(entry, buff_settings)

		if not lookup or next(lookup) == nil then
			return "no keyword for " .. tostring(entry.keyword_group or entry.keyword)
		elseif time_mode ~= nil then
			return "a keyword rule has no Time (s), but mode " .. tostring(time_mode) .. " shows it"
		end

		return nil
	elseif rule == RULES.provider then
		if type(providers[entry.provider]) ~= "function" then
			return "no provider function " .. tostring(entry.provider)
		end

		return nil
	end

	local sources = entry.sources

	if type(sources) ~= "table" or #sources == 0 then
		return "a buff rule without sources"
	elseif rule == R_COMPOUND and #sources ~= 1 then
		return "compound takes exactly one source"
	end

	local number_fields = rule == R_RENDING and { "max_percent", "percent_per_stack", "max_stacks" } or
		rule == R_PRODUCT and { "min_percent" } or {}

	for _, field in pairs(number_fields) do
		if type(entry[field]) ~= "number" then
			return field .. " is not a number"
		end
	end

	-- The stat: none for stacks and active, a name, or for product a list of names.
	local stat = entry.stat

	if rule <= R_ACTIVE then
		if stat ~= nil then
			return "stacks and active read no stat"
		end
	elseif rule == R_PRODUCT then
		if type(stat) ~= "table" or #stat == 0 then
			return "stat is not a list of stat names"
		end

		for k = 1, #stat do
			if type(stat[k]) ~= "string" then
				return "stat is not a list of stat names"
			end
		end

		-- It shows no Time (s): a poll reads its sources' stacks only.
		for mode, kind in pairs(text) do
			if kind == "time" then
				return "the product rule has no Time (s), but mode " .. tostring(mode) .. " shows it"
			end
		end
	elseif type(stat) ~= "string" then
		return "stat is not a stat name"
	end

	-- A source is its template name; every value is the template's.
	for k = 1, #sources do
		local source = sources[k]
		local where = "source " .. k .. " "

		if type(source) ~= "table" or type(source[1]) ~= "string" then
			return where .. "has no template name"
		end

		for key in pairs(source) do
			if key ~= 1 then
				return where .. "has a field " .. tostring(key) .. "; values come from BuffTemplates"
			end
		end
	end

	if time_mode ~= nil and time == nil then
		return "mode " .. tostring(time_mode) .. " shows Time (s), which needs time = \"window\" or \"drain\""
	end

	-- A silent point names one of the entry's own sources and is a stack count.
	for name, k in pairs(entry.silent_at or {}) do
		local own = false

		for n = 1, #sources do
			own = own or sources[n][1] == name
		end

		if not own then
			return "silent_at names " .. tostring(name) .. ", which is not one of its sources"
		elseif type(k) ~= "number" or k < 1 or k % 1 ~= 0 then
			return "silent_at of " .. name .. " is not a stack count of 1 or more"
		end
	end

	return nil
end

-- compile() is split in parts, each under LuaJIT's 60 upvalues per function.

-- Fresh per-entry and per-source tables.
local function new_compiled_tables()
	E_ID, IS_DOT, VALID, E_TOGGLE, E_RELEVANCE, E_RULE, E_FIRST, E_LAST = {}, {}, {}, {}, {}, {}, {}, {}
	E_MAX_PERCENT, E_PER_STACK, E_MAX_STACKS, E_MIN_PERCENT = {}, {}, {}, {}
	E_STATS, E_LIVE = {}, {}
	E_MODE_SETTING, E_MODE_DEFAULT, E_TEXT = {}, {}, {}
	E_LAYOUT_SETTING, E_LAYOUT_DEFAULT, E_LAYOUT_CENTER = {}, {}, {}
	E_DOT_SETTING, E_DOT_DEFAULT, E_ALWAYS_ICON = {}, {}, {}
	E_PROVIDER, KW_LIST, KW_N, KW_GROUP = {}, {}, {}, {}
	C_KIND, C_KEY, C_BY_PERCENT, C_BIAS, C_GE, C_STEPS, C_N, C_DEFAULT = {}, {}, {}, {}, {}, {}, {}, {}
	S_ENTRY, S_NAME, S_OFF, S_OP, S_PER, S_BASE = {}, {}, {}, {}, {}, {}
	S_CAP, S_VALUE, S_DURATION, S_TIERS, S_SWITCH_FUNC = {}, {}, {}, {}, {}
	GROUP_LOOKUP, GROUP_BIT = {}, {}
	NUM_SOURCES, NUM_GROUPS = 0, 0
end

-- Entry i's own fields. An invalid entry keeps its id and category, and nothing else of it is
-- read: it is never enabled.
local function compile_entry(i, entry, valid, providers)
	VALID[i] = valid
	E_ID[i] = type(entry.id) == "string" and entry.id or "invalid_" .. i
	IS_DOT[i] = entry.category == "dot"
	Status.EDGED[i] = entry.edge == true
	E_TOGGLE[i] = entry.toggle or false
	E_RELEVANCE[i] = RELEVANCES[entry.relevance] or REL_NONE
	E_RULE[i] = valid and RULES[entry.rule] or R_STACKS
	E_MAX_PERCENT[i] = entry.max_percent or 0
	E_PER_STACK[i] = entry.percent_per_stack or 1
	E_MAX_STACKS[i] = entry.max_stacks or 0
	E_MIN_PERCENT[i] = entry.min_percent or 0
	E_MODE_SETTING[i] = valid and entry.mode and entry.mode[1] or false
	E_MODE_DEFAULT[i] = valid and entry.mode and entry.mode[2] or false
	E_LAYOUT_SETTING[i] = valid and entry.layout and entry.layout[1] or false
	E_LAYOUT_DEFAULT[i] = valid and entry.layout and entry.layout[2] or false
	E_LAYOUT_CENTER[i] = valid and entry.layout and entry.layout.center or false
	E_DOT_SETTING[i] = valid and entry.dot_display and entry.dot_display[1] or false
	E_DOT_DEFAULT[i] = valid and entry.dot_display and entry.dot_display[2] or false
	E_ALWAYS_ICON[i] = entry.always_icon == true
	E_PROVIDER[i] = valid and entry.provider and providers[entry.provider] or false
	TIMER.entry(i, entry, valid)

	local text = {}

	if valid then
		for mode, kind in pairs(entry.text) do
			text[mode] = TEXT_KINDS[kind]
		end
	else
		text._ = K_NONE
	end

	E_TEXT[i] = text
end

local function compile_color(i, color)
	if type(color) == "string" then
		C_KIND[i], C_KEY[i] = C_MOD, color
	elseif is_color(color) then
		C_KIND[i], C_KEY[i] = C_CONST, color
	else
		local steps = color.ge or color.le

		C_KIND[i], C_KEY[i] = C_LADDER, false
		C_BY_PERCENT[i] = color.by == "percent"
		C_BIAS[i] = color.bias or 0
		C_GE[i] = color.ge ~= nil
		C_STEPS[i], C_N[i] = steps, #steps
		C_DEFAULT[i] = color.default
	end
end

-- A keyword entry's keywords, and its group (shared by entries with the same group or keyword).
local function compile_keywords(i, entry, buff_settings, group_of_key)
	KW_LIST[i], KW_N[i], KW_GROUP[i] = false, 0, 0

	if not VALID[i] or E_RULE[i] ~= R_KEYWORD then
		return
	end

	local key = entry.keyword_group and "group:" .. entry.keyword_group or "keyword:" .. entry.keyword
	local g = group_of_key[key]
	local lookup = keyword_lookup(entry, buff_settings)

	if not g then
		g = NUM_GROUPS + 1
		NUM_GROUPS = g
		group_of_key[key] = g
		GROUP_LOOKUP[g] = lookup
		GROUP_BIT[g] = bit_lshift(1, g - 1)
	end

	local list = {}

	for keyword in pairs(lookup) do
		list[#list + 1] = keyword
	end

	table_sort(list)
	KW_LIST[i], KW_N[i], KW_GROUP[i] = list, #list, g
end

-- The derivation of the sources' values sits in a block: the main chunk is close to Lua's 200 locals.
local compile_sources

do
	local table_concat = table.concat
	-- BuffSettings.stat_buff_types of the stats a source can carry.
	local ADDITIVE, MULTIPLICATIVE = "additive_multiplier", "multiplicative_multiplier"

	-- The first of `stats` (a list) that `template` carries, and its value: in stat_buffs, then in
	-- conditional_stat_buffs (Skullcrusher's, which counts while the enemy is staggered; the indicator
	-- shows it regardless), then in conditional_switch_stat_buffs, a list of stat tables of which the
	-- template's conditional_switch_stat_buffs_func picks one (ConditionalSwitchStatBuff,
	-- scripts/extension_systems/buff/buffs/conditional_switch_stat_buff.lua:7-19): then the third
	-- result is the list of its values, a table without the stat counting as 1. Init only.
	local function find_stat(template, stats)
		local plain, conditional = template.stat_buffs, template.conditional_stat_buffs
		local switch = template.conditional_switch_stat_buffs

		plain = type(plain) == "table" and plain or nil
		conditional = type(conditional) == "table" and conditional or nil
		switch = type(switch) == "table" and switch or nil

		for k = 1, #stats do
			local key = stats[k]
			local value = plain and plain[key]

			if value == nil and conditional then
				value = conditional[key]
			end

			if value ~= nil then
				return key, value, nil
			end

			if switch then
				local tiers, found = {}, false

				for n = 1, #switch do
					local stat_table, tier = switch[n], nil

					if type(stat_table) == "table" then
						tier = stat_table[key]
					end

					if tier == nil then
						tier = 1
					else
						found = true
					end

					tiers[n] = tier
				end

				if found then
					return key, nil, tiers
				end
			end
		end

		return nil
	end

	-- Source s (template `name`) of buff entry i, from the game's templates: nil when it counts, else
	-- why not. As the game's stats (Buff.stat_buff_stacking_count and _calculate_stat_buffs,
	-- scripts/extension_systems/buff/buffs/buff.lua:455-462, 750-794), a template counts at most
	-- max_stat_stacks or max_stacks of its stacks (not max_stacks_cap: externally controlled adds pass
	-- that), and its value applies once per counted stack: added for an additive stat, multiplied for a
	-- multiplicative one. So:
	--   rending, strongest           the percent per stack: the additive value x 100
	--   sources                      the percent per source present: the additive value x 100, which
	--                                needs a cap of 1 (the rule counts presence, not stacks)
	--   compound                     the base of the power: the multiplicative value itself
	--   product                      add: the additive value per stack; mul: the multiplier, once while
	--                                present (max_stacks 1); pow: the multiplier to the power of the
	--                                capped stacks (max_stacks above 1); switch: a multiplier in
	--                                conditional_switch_stat_buffs (max_stacks 1), the value the
	--                                template's function picks, read at each poll (the Icon of Purity's
	--                                banner)
	-- A multiplier itself, not 1 + (value - 1): 1.06 - 1 is not 0.06 in doubles. A template without
	-- max_stacks would count once per instance in the game, which a poll cannot (it stamps a source
	-- once per poll, and reads its stacks only with max_stacks): every registry template has
	-- max_stacks, and a source without is off, also with max_stat_stacks. Runs once per Status.init.
	local function derive_source(s, i, name, templates, stat_types)
		local template = rawget(templates, name)

		if type(template) ~= "table" then
			return "it is not in BuffTemplates"
		end

		local max_stacks = template.max_stacks
		local cap = template.max_stat_stacks or max_stacks

		if type(max_stacks) ~= "number" or max_stacks < 1 then
			return "it has no max_stacks"
		elseif type(cap) ~= "number" or cap < 1 then
			return "its max_stat_stacks is not a stack count"
		elseif template.stack_offset ~= nil then
			return "its stacks are offset (stack_offset)"
		end

		local rule = E_RULE[i]

		if rule > R_ACTIVE then
			if template.stat_buff_multiplier ~= nil or template.stat_buff_multipliers ~= nil then
				return "its value is scaled at runtime (stat_buff_multiplier)"
			end

			local stats = E_STATS[i]
			local stat, value, tiers = find_stat(template, stats)

			if not stat then
				return "it carries none of " .. table_concat(stats, ", ")
			end

			local kind = stat_types and rawget(stat_types, stat)

			if kind ~= ADDITIVE and kind ~= MULTIPLICATIVE then
				return string_format("%s is not an additive or multiplicative stat (%s)", stat, tostring(kind))
			elseif tiers then
				local switch_func = template.conditional_switch_stat_buffs_func

				if rule ~= R_PRODUCT or kind ~= MULTIPLICATIVE or cap ~= 1 or type(switch_func) ~= "function" then
					return stat .. " switches between values in a way the indicator does not support"
				end

				for n = 1, #tiers do
					if type(tiers[n]) ~= "number" then
						return stat .. " is not a number"
					end
				end
			elseif type(value) ~= "number" then
				return stat .. " is not a number"
			end

			if tiers then
				S_OP[s], S_TIERS[s], S_SWITCH_FUNC[s] = OP_SWITCH, tiers, template.conditional_switch_stat_buffs_func
			elseif rule == R_RENDING or rule == R_STRONGEST or rule == R_SOURCES then
				if kind ~= ADDITIVE then
					return stat .. " is not additive"
				elseif rule == R_SOURCES and cap ~= 1 then
					return "it counts up to " .. cap .. " stacks, and the indicator counts each source once"
				end

				S_PER[s] = value * 100
			elseif rule == R_COMPOUND then
				if kind ~= MULTIPLICATIVE then
					return stat .. " is not multiplicative"
				end

				S_BASE[s] = value
			elseif kind == ADDITIVE then
				S_OP[s], S_PER[s] = OP_ADD, value
			elseif cap == 1 then
				S_OP[s], S_VALUE[s] = OP_MUL, value
			else
				S_OP[s], S_BASE[s] = OP_POW, value
			end
		end

		local duration = template.duration

		S_CAP[s] = cap
		S_DURATION[s] = type(duration) == "number" and duration > 0 and duration or false

		return nil
	end

	-- Why every buff source is off without BuffTemplates (compile logs it once).
	local NO_TEMPLATES = "BuffTemplates is missing"

	-- A buff entry's sources, numbered on from NUM_SOURCES, with their values from `templates` (the
	-- game's BuffTemplates, or nil). A source that does not count keeps the defaults, is reported in
	-- one log line (unless BuffTemplates itself is missing, reported once by compile) and is never
	-- routed; an entry none of whose sources counts is never enabled (E_LIVE).
	function compile_sources(i, entry, templates, stat_types)
		local stat = entry.stat
		local live = false

		E_FIRST[i] = NUM_SOURCES + 1
		E_STATS[i] = type(stat) == "string" and { stat } or type(stat) == "table" and stat or false

		if VALID[i] and E_RULE[i] < R_KEYWORD then
			local sources = entry.sources

			for k = 1, #sources do
				local source = sources[k]
				local s = NUM_SOURCES + 1
				local name = source[1]

				NUM_SOURCES = s
				S_ENTRY[s] = i
				S_NAME[s] = name
				S_OFF[s], S_OP[s], S_PER[s], S_BASE[s], S_VALUE[s] = false, 0, 0, 1, 1
				S_CAP[s], S_DURATION[s], S_TIERS[s], S_SWITCH_FUNC[s] = false, false, false, false

				local problem = NO_TEMPLATES

				if templates then
					problem = derive_source(s, i, name, templates, stat_types)
				end

				-- Its timing (the timer model), from the template of a source that counts.
				TIMER.source(s, i, name, not problem and rawget(templates, name) or nil)

				if problem then
					S_OFF[s] = problem

					if templates and LOG then
						LOG(string_format("Healthbars: the status indicator %s does not count %s: %s", E_ID[i], name,
							problem))
					end
				else
					live = true
				end
			end
		end

		E_LAST[i] = NUM_SOURCES
		E_LIVE[i] = live
	end
end

-- The scratch, the resolved tables and the caches, sized for the compiled registry.
local function new_scratch(count)
	local sources = NUM_SOURCES

	S_GEN, S_STACKS = filled(sources, 0), filled(sources, 0)
	S_TIER_NOW, S_WANT = filled(sources, 1), filled(sources, false)
	TIMER.size(sources)
	E_HIT = filled(count, 0)
	G_NAME = filled(NUM_GROUPS, false)
	NEW_LIST, NEW_STACKS, NEW_PERCENT = filled(count, 0), filled(count, false), filled(count, false)
	NEW_TIME, NEW_NAME = filled(count, false), filled(count, false)
	ENABLED, MODE, TEXT_KIND, WANT_TIME = filled(count, false), filled(count, false), filled(count, K_NONE),
		filled(count, false)
	LAYOUT_MODE, CENTER, DOT_MODE = filled(count, false), filled(count, false), filled(count, false)

	for c = 1, 3 do
		LIST[c], LIST_N[c] = filled(count, 0), 0
		P_LIST[c], P_N[c] = filled(count, 0), 0
		ROUTE[c], ROUTE_NEXT[c] = {}, filled(sources, false)
		WANT_NAMES[c] = false
		ANY[c] = false
	end

	ROUTE_TAIL = {}
	NO_RELEVANCE = filled(count, false)
	RELEVANCE = {}
	KW_MASK = {}
	GEN = 0
	resolved_revision, resolved_full_debug = nil, nil
end

local function compile(registry, providers, buff_settings, templates)
	local count = #registry
	local ids, group_of_key = {}, {}
	local stat_types = type(buff_settings) == "table" and rawget(buff_settings, "stat_buff_types") or nil

	COUNT = count
	new_compiled_tables()
	-- By entry, as IS_DOT: a field, as this file has no local to spare.
	Status.EDGED = {}

	if type(templates) ~= "table" then
		templates = nil

		if LOG then
			LOG("Healthbars: BuffTemplates is missing; the DoT and debuff indicators that read buffs are off")
		end
	end

	for i = 1, count do
		local entry = registry[i]
		local problem = check_entry(entry, ids, providers, buff_settings)

		if problem then
			local message = string_format("Healthbars: status indicator %d (%s) is disabled: %s", i,
				tostring(type(entry) == "table" and entry.id), problem)

			if STRICT then
				error(message, 0)
			elseif LOG then
				LOG(message)
			end

			entry = type(entry) == "table" and entry or {}
		end

		local valid = problem == nil

		compile_entry(i, entry, valid, providers)
		ids[E_ID[i]] = true
		compile_color(i, valid and entry.color or WHITE)
		compile_keywords(i, entry, buff_settings, group_of_key)
		compile_sources(i, entry, templates, stat_types)
	end

	new_scratch(count)

	Status.COUNT = count
	Status.REGISTRY = registry
	Status.IDS = E_ID
	Status.IS_DOT = IS_DOT
end

-- deps:
--   setting(id) -> value or nil   the settings as the caller reads them (HealthbarsCore.lua's
--                                 cached _setting); read only when refresh resolves
--   mod                           its `textures` and `colors` are read whenever an entry is
--                                 presented, never cached: Healthbars.lua replaces mod.colors on
--                                 every setting change
--   buff_settings                 the game's BuffSettings (keywords, group_keywords,
--                                 group_to_keywords, stat_buff_types)
--   buff_templates                the game's BuffTemplates: each source's value, stack cap and
--                                 duration, read here, once (derive_source), and a switch source's
--                                 function, which the poll calls. Without it every buff source is
--                                 off, with one log line
--   providers = { stagger = fn }  fn(unit) -> active, seconds_left or nil (the provider rule)
--   time() -> seconds or nil      the gameplay clock, which the game's buffs keep their time in
--                                 (Status.set_clock; optional: without it a clock set earlier stays)
--   renewals                      HealthbarsRenewals.lua: the sources whose renewals a client sees as
--                                 hits and their slots (its SLOT and SLOTS); optional: without it no
--                                 source has any
--   log(message)                  where a disabled registry entry is reported (once per entry), a
--                                 source that does not count (once per source), and what the field
--                                 check finds (once per field)
--   strict                        tests: a registry entry that fails validation raises instead (a
--                                 source the game's templates do not support never raises: it is
--                                 game data, not the registry)
--   registry                      tests: another registry
function Status.init(deps)
	if type(deps) ~= "table" or type(deps.setting) ~= "function" or type(deps.mod) ~= "table" then
		error("Status.init: deps.setting (a function) and deps.mod are required", 2)
	end

	SETTING = deps.setting
	MOD = deps.mod
	LOG = deps.log
	STRICT = deps.strict == true
	EXT_CHECKED, BUFF_CHECKED = false, false
	BUFFS_OFF, PROGRESS_OFF, KEYWORDS_OFF, SWITCH_OFF = false, false, false, false

	if deps.time ~= nil then
		Status.set_clock(deps.time)
	end

	local renewals = deps.renewals

	TIMER.slot_of, TIMER.slots = renewals and renewals.SLOT or {}, renewals and renewals.SLOTS or 0
	compile(deps.registry or REGISTRY, deps.providers or {}, deps.buff_settings, deps.buff_templates)

	return Status
end

-- ---------------------------------------------------------------------------
-- Settings resolution
-- ---------------------------------------------------------------------------

-- Resolves the settings for the key (revision, full_debug); does nothing while the key is
-- unchanged. It is lazy, at the first update after a change: Healthbars.lua bumps the revision
-- before it rebuilds mod.colors and the Psykhanium flags, and the full-debug flag also changes
-- without a revision.
--
-- Every caller passes the same key: HealthbarsCore.lua's settings revision and the live flag
-- `mod._psykhanium_full_debug_display == true`. Two callers with different keys in one frame
-- would resolve twice a frame.
--
-- A resolution refills the route tables in place, so it allocates nothing once they have held the
-- same names. A DMF slider drag bumps the revision every frame and costs one resolution a frame.
function Status.refresh(revision, full_debug)
	if revision == resolved_revision and full_debug == resolved_full_debug then
		return
	end

	-- Taken at the end, so that a resolution that an error cut short is made again
	resolved_revision = nil
	counters.resolves = counters.resolves + 1

	local setting = SETTING

	for i = 1, COUNT do
		local rule = E_RULE[i]

		-- An entry whose reads the field check turned off stays off, and so does a buff entry none of
		-- whose sources counts.
		ENABLED[i] = VALID[i] and (rule >= R_KEYWORD or E_LIVE[i]) and
			not (BUFFS_OFF and rule < R_KEYWORD or KEYWORDS_OFF and rule == R_KEYWORD) and
			(full_debug or setting(E_TOGGLE[i]) == true)

		local mode = false
		local mode_setting = E_MODE_SETTING[i]

		if mode_setting then
			mode = setting(mode_setting) or E_MODE_DEFAULT[i]
		end

		MODE[i] = mode

		local text = E_TEXT[i]
		local kind = mode and text[mode] or text._

		TEXT_KIND[i] = kind

		local layout_setting = E_LAYOUT_SETTING[i]
		local layout_mode = false

		if layout_setting then
			layout_mode = setting(layout_setting) or E_LAYOUT_DEFAULT[i]
		end

		LAYOUT_MODE[i] = layout_mode
		CENTER[i] = E_LAYOUT_CENTER[i] ~= false and layout_mode == E_LAYOUT_CENTER[i]

		local dot_setting = E_DOT_SETTING[i]

		DOT_MODE[i] = dot_setting and (setting(dot_setting) or E_DOT_DEFAULT[i]) or false
	end

	-- Which entries compute their time, and what the scan reads per source: a switch's value, or
	-- the time (the timer model).
	TIMER.resolve()

	local tail = ROUTE_TAIL

	for combo = 1, 3 do
		local dots, debuffs = combo >= 2, combo ~= 2
		local list, route, route_next, p_list = LIST[combo], ROUTE[combo], ROUTE_NEXT[combo], P_LIST[combo]
		local n, want_names, p_n = 0, false, 0

		table_clear(route)
		table_clear(tail)

		for i = 1, COUNT do
			if ENABLED[i] and (dots and IS_DOT[i] or debuffs and not IS_DOT[i]) then
				n = n + 1
				list[n] = i

				local rule = E_RULE[i]

				if rule == R_KEYWORD then
					want_names = true
				elseif rule > R_KEYWORD then
					p_n = p_n + 1
					p_list[p_n] = i
				end

				-- A source that does not count is never routed, so a poll never stamps it.
				for s = E_FIRST[i], E_LAST[i] do
					if not S_OFF[s] then
						local name = S_NAME[s]
						local last = tail[name]

						route_next[s] = false

						if last then
							route_next[last] = s
						else
							route[name] = s
						end

						tail[name] = s
					end
				end
			end
		end

		LIST_N[combo] = n
		P_N[combo] = p_n
		WANT_NAMES[combo] = want_names
		ANY[combo] = n > 0
	end

	DOT_FONT = setting("dot_text_font_size") or DEFAULT_FONT_SIZE
	DEBUFF_FONT = setting("debuff_text_font_size") or DEFAULT_FONT_SIZE
	NUMBERS_ONLY = setting("dot_numbers_only") == true
	resolved_revision, resolved_full_debug = revision, full_debug
end

-- ---------------------------------------------------------------------------
-- Per-target state
-- ---------------------------------------------------------------------------

local function relevance_of(breed)
	if breed == nil then
		return NO_RELEVANCE
	end

	local name = breed.name
	local relevance = name ~= nil and RELEVANCE[name]

	if relevance then
		return relevance
	end

	relevance = table_new(COUNT, 0)

	for i = 1, COUNT do
		local kind = E_RELEVANCE[i]

		relevance[i] = kind == REL_NONE or kind == REL_ARMOURED and ARMOURED[breed.armor_type] == true or
			kind == REL_MALFUNCTION and MALFUNCTION_BREEDS[name] == true
	end

	if name ~= nil then
		RELEVANCE[name] = relevance
	end

	return relevance
end

-- A target's state. Its fields:
--   version, timer, polls   the load that made it; the caller's poll timer and due-tick count
--   relevance               which entries apply to the breed (shared, read only)
--   n                       active entries now, list[1..n]; 0 after Status.clear
--   sig_n, list, on         the visibility signature: its entries in registry order, and a flag
--                           per entry; list[1..n] is the active list whenever n > 0
--   stacks, name            exact values, the same in the signature and in the last poll
--   sig_percent, percent    the percent the signature holds; the last poll's
--   time                    the last poll's Time (s), as the timer model encodes it: false (none),
--                           true (unknown), seconds, or an estimate's seconds negated
--   hits                    per slot of HealthbarsRenewals.lua: the gameplay time of the last hit that
--                           renewed that source on this enemy, or false. One older than the copy's start
--                           counts for nothing, so only a removal changes it
--   seen_n, seen_start      per slot, what the last poll with a client's copy saw: its stacks (0 before
--                           the first) and its start. They stay when the effect ends: the rules may then
--                           look at a weapon for nothing (HealthbarsRenewals.lua)
--   hit_wait                per slot, until when a removal keeps hits from counting, or false
--   warn, warned            per entry, the HUD's time from which its icon pulses because the effect is
--                           about to end, or false; and whether any does (Status.warn_step)
--   warn_slot               per entry, the slot the last boss bar write gave it (Layout.pulse_boss)
--   dirty, shown_n, shown_on, shown_text, shown_color
--                           the shown baseline: what the writer last wrote, and whether a poll or
--                           a clear changed what it would write
--   applied_revision, applied_label_row   the settings revision and label row of the last write; a
--                           boss state's label row is the boss writer's row key (true, false or the
--                           boss name's left edge, HealthbarsLayout.lua's Layout.apply_boss)
--   boss_stamp              the stamp of the last boss bar write of this state (HealthbarsLayout.lua's
--                           Layout.apply_boss), 0 before the first
-- About 3.9 KB with 16 entries and 13 slots. It references no buff, extension, widget or marker.
function Status.new_state(breed, timer)
	return {
		version = VERSION,
		timer = timer,
		polls = 0,
		relevance = relevance_of(breed),
		n = 0,
		sig_n = 0,
		list = new_array(),
		on = new_array(),
		stacks = new_array(),
		name = new_array(),
		sig_percent = new_array(),
		percent = new_array(),
		time = new_array(),
		hits = filled(TIMER.slots, false),
		seen_n = filled(TIMER.slots, 0),
		seen_start = filled(TIMER.slots, false),
		hit_wait = filled(TIMER.slots, false),
		warn = new_array(),
		warned = false,
		warn_slot = new_array(),
		dirty = false,
		shown_n = 0,
		shown_on = new_array(),
		shown_text = new_array(),
		shown_color = new_array(),
		applied_revision = -1,
		applied_label_row = false,
		boss_stamp = 0,
	}
end

-- Makes a state of this load as new for another target (a pooled entry reused), without
-- allocating once the breed's relevance exists. Without a breed (a released entry) it references
-- only the engine's constants.
function Status.reset_state(st, breed, timer)
	local list, on, stacks, name, sig_percent = st.list, st.on, st.stacks, st.name, st.sig_percent
	local percent, time, shown_on, shown_text, shown_color = st.percent, st.time, st.shown_on, st.shown_text,
		st.shown_color
	local warn, warn_slot = st.warn, st.warn_slot

	for i = 1, COUNT do
		list[i], on[i], stacks[i], name[i], sig_percent[i] = false, false, false, false, false
		percent[i], time[i], shown_on[i], shown_text[i], shown_color[i] = false, false, false, false, false
		warn[i], warn_slot[i] = false, false
	end

	local hits, seen_n, seen_start, hit_wait = st.hits, st.seen_n, st.seen_start, st.hit_wait

	for slot = 1, TIMER.slots do
		hits[slot], seen_n[slot], seen_start[slot], hit_wait[slot] = false, 0, false, false
	end

	st.version, st.timer, st.polls = VERSION, timer, 0
	st.relevance = relevance_of(breed)
	st.n, st.sig_n, st.shown_n = 0, 0, 0
	st.dirty, st.warned = false, false
	st.applied_revision, st.applied_label_row, st.boss_stamp = -1, false, 0

	return st
end

-- ---------------------------------------------------------------------------
-- Text and colour
-- ---------------------------------------------------------------------------

local function int_text(value)
	local text = INT_TEXT[value]

	if text == nil then
		text = tostring(value)
		INT_TEXT[value] = text
	end

	return text
end

-- What entry i shows as text, from the state's last poll and the resolved mode. Cached strings,
-- equal to 26.10.24's tostring, "%d%%" of the rounded percent and "%g". A time (see the timer model)
-- is "" (none), "?" (unknown), its seconds rounded up, or an estimate's with "~" before them unless the
-- player turned that off; never "0".
local function text_of(st, i)
	local kind = TEXT_KIND[i]

	if kind == K_STACKS then
		local stacks = st.stacks[i]

		if not stacks then
			return ""
		end

		return int_text(stacks)
	elseif kind == K_NONE then
		return ""
	elseif kind == K_PERCENT then
		-- Rounded half up: 0.1-0.4 down, 0.5-0.9 up.
		local rounded = math_floor((st.percent[i] or 0) + 0.5)
		local text = PERCENT_TEXT[rounded]

		if text == nil then
			text = string_format("%d%%", rounded)
			PERCENT_TEXT[rounded] = text
		end

		return text
	elseif kind == K_TIME then
		local time = st.time[i]

		if time == false then
			return ""
		elseif time == true then
			return "?"
		elseif time > 0 then
			return int_text(math_ceil(time))
		end

		-- An estimate: its text under its seconds as a negative key.
		local key = -math_ceil(-time)
		local text = INT_TEXT[key]

		if text == nil then
			text = TIMER.prefix .. -key
			INT_TEXT[key] = text
		end

		return text
	end

	local value = st.stacks[i] or 0
	local text = DECIMAL_TEXT[value]

	if text == nil then
		text = string_format("%g", value)
		DECIMAL_TEXT[value] = text
	end

	return text
end

local function color_of(st, i)
	local kind = C_KIND[i]

	if kind == C_MOD then
		local colors = MOD.colors
		local color = colors and colors[C_KEY[i]]

		return color or WHITE
	elseif kind == C_CONST then
		return C_KEY[i]
	end

	local value

	if C_BY_PERCENT[i] then
		value = (st.percent[i] or 0) + C_BIAS[i]
	else
		value = st.stacks[i] or 0
	end

	local steps = C_STEPS[i]

	if C_GE[i] then
		for k = 1, C_N[i], 2 do
			if value >= steps[k] then
				return steps[k + 1]
			end
		end
	else
		for k = 1, C_N[i], 2 do
			if value <= steps[k] then
				return steps[k + 1]
			end
		end
	end

	return C_DEFAULT[i]
end

-- ---------------------------------------------------------------------------
-- Rules and change detection
-- ---------------------------------------------------------------------------

local function learn_mask(buff, name)
	local template = buff._template

	if template == nil then
		template = buff:template()
	end

	local keywords = template and template.keywords
	local mask = 0

	if keywords then
		for k = 1, #keywords do
			local keyword = keywords[k]

			for g = 1, NUM_GROUPS do
				if GROUP_LOOKUP[g][keyword] then
					mask = bit_bor(mask, GROUP_BIT[g])
				end
			end
		end
	end

	KW_MASK[name] = mask

	return mask
end

-- Combines buff entry i's sources stamped in this poll into NEW_STACKS, NEW_PERCENT, NEW_TIME and
-- NEW_NAME; returns whether the entry is active. Two ways to read a source: its stacks, as
-- current_stacks gives them (0 for a template that does not stack), or its presence (stamped).
-- Each rule keeps 26.10.24's operations in their order.
local function combine(i, gen)
	local rule = E_RULE[i]
	local first, last = E_FIRST[i], E_LAST[i]
	local s_gen, s_stacks = S_GEN, S_STACKS

	if rule <= R_ACTIVE then
		-- stacks: the sum of the stacks (Bleed, Burn, Warpfire, Toxin); active: the same, without a
		-- value (Phosphor Burn).
		local sum = 0

		for s = first, last do
			if s_gen[s] == gen then
				sum = sum + s_stacks[s]
			end
		end

		if sum <= 0 then
			return false
		end

		NEW_STACKS[i] = rule == R_STACKS and sum or false
		NEW_PERCENT[i] = false
	elseif rule == R_RENDING then
		-- Brittleness: capped stacks x percent per stack, summed, at most max_percent; its stacks are
		-- that percent in rending_debuff's stacks, at most max_stacks.
		local total = 0

		for s = first, last do
			if s_gen[s] == gen then
				local stacks = s_stacks[s]

				if stacks > 0 then
					local cap = S_CAP[s]

					if stacks > cap then
						stacks = cap
					end

					total = total + stacks * S_PER[s]
				end
			end
		end

		local percent = math_min(total, E_MAX_PERCENT[i])

		if percent <= 0 then
			return false
		end

		NEW_PERCENT[i] = percent
		NEW_STACKS[i] = math_min(percent / E_PER_STACK[i], E_MAX_STACKS[i])
	elseif rule == R_STRONGEST then
		-- Skullcrusher, Thunderstrike: the source with the most (capped) stacks; the first wins a tie.
		local best, per = 0, 0

		for s = first, last do
			if s_gen[s] == gen then
				local stacks = s_stacks[s]

				if stacks > 0 then
					local cap = S_CAP[s]

					if cap and stacks > cap then
						stacks = cap
					end

					if stacks > best then
						best, per = stacks, S_PER[s]
					end
				end
			end
		end

		if best <= 0 then
			return false
		end

		NEW_STACKS[i], NEW_PERCENT[i] = best, best * per
	elseif rule == R_SOURCES then
		-- Melee damage taken: the percents of the sources present, summed in list order; its stacks
		-- are their number.
		local present, percent = 0, 0

		for s = first, last do
			if s_gen[s] == gen then
				present = present + 1
				percent = percent + S_PER[s]
			end
		end

		if present <= 0 then
			return false
		end

		NEW_STACKS[i], NEW_PERCENT[i] = present, percent
	elseif rule == R_PRODUCT then
		-- Increased damage taken: the additions from 0, then 1 + that, then in list order the
		-- multipliers, the powers and the switches.
		local add = 0

		for s = first, last do
			if S_OP[s] == OP_ADD and s_gen[s] == gen then
				local stacks = s_stacks[s]

				if stacks > 0 then
					local cap = S_CAP[s]

					if cap and stacks > cap then
						stacks = cap
					end

					add = add + stacks * S_PER[s]
				end
			end
		end

		local total = 1 + add

		for s = first, last do
			local op = S_OP[s]

			if op ~= OP_ADD and s_gen[s] == gen then
				if op == OP_MUL then
					if s_stacks[s] > 0 then
						total = total * S_VALUE[s]
					end
				elseif op == OP_POW then
					local stacks = s_stacks[s]

					if stacks > 0 then
						local cap = S_CAP[s]

						if cap and stacks > cap then
							stacks = cap
						end

						total = total * math_pow(S_BASE[s], stacks)
					end
				elseif s_stacks[s] > 0 then
					-- switch: the value this poll's scan picked.
					total = total * S_TIER_NOW[s]
				end
			end
		end

		local percent = (total - 1) * 100

		if percent < E_MIN_PERCENT[i] then
			return false
		end

		NEW_STACKS[i], NEW_PERCENT[i] = false, percent
	else
		-- compound, Empyric Shock: its multiplier ^ capped stacks, as a percent.
		if s_gen[first] ~= gen then
			return false
		end

		local stacks = s_stacks[first]

		if stacks <= 0 then
			return false
		end

		local cap = S_CAP[first]

		if stacks > cap then
			stacks = cap
		end

		NEW_STACKS[i], NEW_PERCENT[i] = stacks, (math_pow(S_BASE[first], stacks) - 1) * 100
	end

	NEW_NAME[i] = false
	NEW_TIME[i] = WANT_TIME[i] and combine_time(i, gen) or false

	return true
end

-- Whether two signature percents print alike, as 26.10.24's signature compared tostring(percent):
-- equal for every reachable value pair (the tests check all Increased damage taken compositions).
-- Different values only print alike within 1e-9 of each other (%.14g resolves 1e-10 below 1e4,
-- and the percents stay below 8,452), so only float noise from equal-valued sources is formatted.
local function same_percent(a, b)
	if a == b then
		return true
	elseif a == false or b == false then
		return false
	end

	local difference = a - b

	if difference > 1e-9 or difference < -1e-9 then
		return false
	end

	counters.percent_formats = counters.percent_formats + 1

	return tostring(a) == tostring(b)
end

Status.same_percent = same_percent

-- The poll's new active list NEW_LIST[1..n] against the state's two baselines.
--
-- 1. The visibility signature (26.10.24's _debuff_signature): which entries, and per entry its
--    template name, stacks and percent, not its time. Only keyword entries carry a name that can
--    change; the constant names of Chordclaw Bleed and Phosphor Burn compare equal anyway.
-- 2. The shown baseline: whether the slots still hold what this poll would show (set, text and
--    colour per entry). Every other slot input comes from the settings or the label row, which the
--    caller compares with applied_revision and applied_label_row, but for the warnings, whose changes
--    Status.warn_step marks itself. A new slot input (a later increment) must be added to text_of or
--    color_of, or to that comparison.
local function commit(st, n)
	local list, on, stacks, name, sig_percent = st.list, st.on, st.stacks, st.name, st.sig_percent
	local new_list, new_stacks, new_name, new_percent = NEW_LIST, NEW_STACKS, NEW_NAME, NEW_PERCENT
	local changed = n ~= st.sig_n

	if not changed then
		for k = 1, n do
			local i = new_list[k]

			if not on[i] or new_stacks[i] ~= stacks[i] or new_name[i] ~= name[i] or
				not same_percent(new_percent[i], sig_percent[i]) then
				changed = true

				break
			end
		end
	end

	if changed then
		for k = 1, st.sig_n do
			on[list[k]] = false
		end

		for k = 1, n do
			local i = new_list[k]

			list[k] = i
			on[i] = true
			stacks[i], name[i], sig_percent[i] = new_stacks[i], new_name[i], new_percent[i]
		end

		st.sig_n = n
	end

	local percent, time, new_time = st.percent, st.time, NEW_TIME

	for k = 1, n do
		local i = new_list[k]

		percent[i], time[i] = new_percent[i], new_time[i]
	end

	st.n = n

	if not st.dirty then
		if n ~= st.shown_n then
			st.dirty = true
		else
			local shown_on, shown_text, shown_color = st.shown_on, st.shown_text, st.shown_color

			for k = 1, n do
				local i = list[k]

				if not shown_on[i] or text_of(st, i) ~= shown_text[i] or color_of(st, i) ~= shown_color[i] then
					st.dirty = true

					break
				end
			end
		end
	end

	return changed
end

-- ---------------------------------------------------------------------------
-- Field check
-- ---------------------------------------------------------------------------
--
-- The poll reads private fields of the game's buff extension and buffs, each with its getter as
-- the fallback (scripts/extension_systems/buff/buff_extension_base.lua:74, 82, 958-994;
-- buffs/buff.lua:105-118, 448-453, 637-674). A game patch could rename or remove one. The first
-- poll of a load checks the extension's fields, and the first poll that finds a buff checks that
-- buff's (all buffs share the Buff class):
-- * a raw field missing with its getter there: one log line; the poll reads through the getter
--   from then on (per access, counted in counters.fallbacks);
-- * a field missing together with its getter: one log line, and what reads it is turned off: the
--   buff rules without the buff list, a buff's name, template or stack count; the buff sources'
--   Time (s) without duration progress (duration_progress() first, as proc buffs override it, then
--   _duration_progress); the keyword rules without the keywords; the switch read without the
--   buff's template data or context (buff.lua:82-118, 915-921): a switch source then counts its
--   first value, the Icon of Purity x1.15, as a client does anyway. The settings are resolved again
--   at once, and the poll goes on to its commit, so what the state shows stays right (Stagger, and
--   whatever was not turned off). Nothing else is turned off.
-- The timer model checks the fields only Time (s) reads (duration(), _start_time, _next_interval_t,
-- _is_server) at their first read in Time (s), with its own fallbacks and log lines, and resolves
-- nothing again (see there).

local BUFFS_OFF_TEXT = "the DoT and debuff indicators that read buffs are off"
local KEYWORDS_OFF_TEXT = "the keyword indicators (Electrocuted, Weapon Malfunction) are off"
local SWITCH_OFF_TEXT = "a buff whose value switches counts its first value (the Icon of Purity x1.15)"

local function report(message)
	if LOG then
		LOG(message)
	end
end

-- Whether a value can be read from the raw field `field` (its value) or else from the getter
-- (`method`); reports a missing field once (this runs once per load). False when both are missing.
local function readable(value, method, owner, field, getter, consequence)
	if value ~= nil then
		return true
	elseif type(method) == "function" then
		report(string_format("Healthbars: the %s has no %s field; the status indicators call %s instead", owner, field,
			getter))

		return true
	end

	report(string_format("Healthbars: the %s has neither %s nor %s; %s", owner, field, getter, consequence))

	return false
end

-- A key no refresh has, so the next one resolves.
local RESOLVE_AGAIN = {}

-- The settings resolved again with the same key, after the field check turned something off.
local function resolve_again()
	local revision, full_debug = resolved_revision, resolved_full_debug

	resolved_revision = RESOLVE_AGAIN
	Status.refresh(revision, full_debug)
end

local function check_extension(ext)
	EXT_CHECKED = true

	local buffs_ok = readable(ext._buffs, ext.buffs, "buff extension", "_buffs", "buffs()", BUFFS_OFF_TEXT)
	local keywords_ok = readable(ext._keywords, ext.has_any_keyword, "buff extension", "_keywords",
		"has_any_keyword()", KEYWORDS_OFF_TEXT)

	if not buffs_ok then
		BUFFS_OFF = true
	end

	if not keywords_ok then
		KEYWORDS_OFF = true
	end

	if not buffs_ok or not keywords_ok then
		resolve_again()
	end
end

local function check_buff(buff)
	BUFF_CHECKED = true

	local context = buff._template_context
	local name_ok = readable(buff._template_name, buff.template_name, "buff", "_template_name", "template_name()",
		BUFFS_OFF_TEXT)
	local template_ok = readable(buff._template, buff.template, "buff", "_template", "template()", BUFFS_OFF_TEXT)
	local stacks_ok = readable(context ~= nil and context.stack_count or nil, buff.stack_count, "buff",
		"_template_context.stack_count", "stack_count()", BUFFS_OFF_TEXT)
	-- What a switch source's template function reads (the scan's switch read).
	local data_ok = readable(buff._template_data, buff.template_data, "buff", "_template_data", "template_data()",
		SWITCH_OFF_TEXT)
	local context_ok = readable(context, buff.template_context, "buff", "_template_context", "template_context()",
		SWITCH_OFF_TEXT)
	local progress_ok = true

	if type(buff.duration_progress) ~= "function" then
		if buff._duration_progress ~= nil then
			report("Healthbars: the buff has no duration_progress(); the status indicators read _duration_progress " ..
				"instead")
		else
			progress_ok = false
			report("Healthbars: the buff has neither duration_progress() nor _duration_progress; Time (s) of the DoT " ..
				"and debuff indicators that read buffs shows nothing")
		end
	end

	if not (name_ok and template_ok and stacks_ok) then
		BUFFS_OFF = true
	end

	if not progress_ok then
		PROGRESS_OFF = true
	end

	if not (data_ok and context_ok) then
		SWITCH_OFF = true
	end

	if BUFFS_OFF or PROGRESS_OFF or SWITCH_OFF then
		resolve_again()
	end
end

-- What the field check found, for the tests: whether it looked at an extension and at a buff, and
-- what it turned off; and what the timer model's own check found (TIMER's flags). Allocates.
function Status.field_check()
	return {
		extension = EXT_CHECKED,
		buff = BUFF_CHECKED,
		buffs_off = BUFFS_OFF,
		progress_off = PROGRESS_OFF,
		keywords_off = KEYWORDS_OFF,
		switch_off = SWITCH_OFF,
		duration_fallback = TIMER.duration_fallback,
		ticks_off = TIMER.ticks_off,
		peer_unknown = TIMER.peer_unknown,
	}
end

-- ---------------------------------------------------------------------------
-- Poll
-- ---------------------------------------------------------------------------

-- One poll of a target with buff extension `ext` and unit `unit`, for the categories of `combo`
-- (1 to 3, see Status.ANY; Status.step handles 0); refresh must have run. One pass over the buff
-- list: each buff costs one route lookup by template name, and only tracked buffs are read further.
-- Then each enabled entry of the combo that applies to the breed combines its sources (registry
-- order is placement order). Returns true when the visibility signature changed.
--
-- Raw fields first (_buffs, _template_name, _template, _template_context.stack_count, _keywords,
-- and for a switch source _template_data and _template_context), with the getter for a missing one;
-- duration_progress is always the method, which proc buffs override. A switch source's value comes
-- from its template's function, called with the buff's data and context (on the host the Icon of
-- Purity's distance test, two Unit.world_position calls, for enemies that carry it). The first poll
-- of a load checks the fields (see the field check above).
--
-- An enemy with nothing on it (no buff, and no keyword while a keyword entry is enabled in the
-- combo) takes a short path: no buff entry can be on without a buff and no keyword entry without a
-- keyword, so only the provider entries (Stagger) run, in the order the entry loop runs them. Its
-- result, its calls (the field check, the getters, the providers) and the counters are the full
-- path's; it only leaves out the reads that would find nothing. An extension without the _keywords
-- field takes the full path, which asks has_any_keyword().
local function poll(st, ext, unit, combo)
	local gen = GEN + 1

	GEN = gen

	if not EXT_CHECKED then
		check_extension(ext)
	end

	-- Added to the counters once, at the end.
	local scanned, fallbacks = 0, 0
	local buffs, buff

	if not BUFFS_OFF then
		buffs = ext._buffs

		if buffs == nil then
			buffs = ext:buffs()
			fallbacks = fallbacks + 1
		end

		buff = buffs[1]
	end

	if buff == nil then
		local quiet = true

		if WANT_NAMES[combo] then
			local keywords = ext._keywords

			quiet = keywords ~= nil and next(keywords) == nil
		end

		if quiet then
			local p_list, relevance = P_LIST[combo], st.relevance
			local n = 0

			-- The entry loop's provider branch.
			for k = 1, P_N[combo] do
				local i = p_list[k]

				if relevance[i] then
					local active, seconds_left = E_PROVIDER[i](unit)

					if active then
						NEW_STACKS[i], NEW_PERCENT[i], NEW_NAME[i] = false, false, false
						NEW_TIME[i] = seconds_left or false
						n = n + 1
						NEW_LIST[n] = i
					end
				end
			end

			local c = counters

			c.polls = c.polls + 1
			c.fallbacks = c.fallbacks + fallbacks

			if n > 0 or st.sig_n > 0 then
				return commit(st, n)
			end

			-- commit(st, 0) with an empty signature: nothing changed, and st.n is 0 already (commit
			-- leaves it at sig_n, clear and reset_state set it to 0), so only the shown baseline can
			-- move.
			if st.shown_n ~= 0 then
				st.dirty = true
			end

			return false
		end
	end

	local g_name = G_NAME

	for g = 1, NUM_GROUPS do
		g_name[g] = false
	end

	if buff ~= nil then
		if not BUFF_CHECKED then
			check_buff(buff)

			if BUFFS_OFF then
				buff = nil
			end
		end

		if buff ~= nil then
			local route, route_next = ROUTE[combo], ROUTE_NEXT[combo]
			local s_gen, s_stacks, s_read, s_want, s_entry, e_hit = S_GEN, S_STACKS, read_time, S_WANT,
				S_ENTRY, E_HIT
			local s_tier = S_TIER_NOW
			local names_left = WANT_NAMES[combo] and NUM_GROUPS or 0

			for b = 2, MAX_BUFFS + 1 do
				scanned = scanned + 1

				local name = buff._template_name

				if name == nil then
					name = buff:template_name()
					fallbacks = fallbacks + 1
				end

				local s = route[name]

				if s then
					local template = buff._template

					if template == nil then
						template = buff:template()
						fallbacks = fallbacks + 1
					end

					local stacks = 0

					if template.max_stacks then
						local context = buff._template_context

						stacks = context ~= nil and context.stack_count or nil

						if stacks == nil then
							stacks = buff:stack_count() or 0
							fallbacks = fallbacks + 1
						end
					end

					repeat
						s_gen[s], s_stacks[s] = gen, stacks

						local want = s_want[s]

						if want then
							if want == 1 then
								-- Its time (the timer model), only for Time (s) and the warning before the end.
								fallbacks = fallbacks + s_read(st, ext, buff, s, stacks, gen)
							else
								-- The template's own switch with this buff's data and context, as
								-- ConditionalSwitchStatBuff.update_stat_buffs calls it every frame. A
								-- client's copy has no source_unit (rpc_add_buff sends none), so there
								-- the function returns its first value.
								local data, context = buff._template_data, buff._template_context

								if data == nil then
									data = buff:template_data()
									fallbacks = fallbacks + 1
								end

								if context == nil then
									context = buff:template_context()
									fallbacks = fallbacks + 1
								end

								local index = S_SWITCH_FUNC[s](data, context)

								s_tier[s] = index and S_TIERS[s][index] or 1
							end
						end

						e_hit[s_entry[s]] = gen
						s = route_next[s]
					until not s
				end

				if names_left > 0 then
					local mask = KW_MASK[name]

					if mask == nil then
						mask = learn_mask(buff, name)
					end

					if mask ~= 0 then
						for g = 1, NUM_GROUPS do
							if g_name[g] == false and bit_band(mask, GROUP_BIT[g]) ~= 0 then
								g_name[g] = name
								names_left = names_left - 1
							end
						end
					end
				end

				buff = buffs[b]

				if buff == nil then
					break
				end
			end
		end
	end

	local list, relevance, e_rule, e_hit = LIST[combo], st.relevance, E_RULE, E_HIT
	local n = 0

	for k = 1, LIST_N[combo] do
		local i = list[k]

		if relevance[i] then
			local rule = e_rule[i]
			local on = false

			if rule < R_KEYWORD then
				on = e_hit[i] == gen and combine(i, gen)
			elseif rule == R_KEYWORD then
				-- Read in every poll, buffs or not, as 26.10.24 did.
				local keywords = ext._keywords
				local keyword_list = KW_LIST[i]

				if keywords ~= nil then
					for k2 = 1, KW_N[i] do
						if keywords[keyword_list[k2]] then
							on = true

							break
						end
					end
				else
					on = ext:has_any_keyword(keyword_list) and true or false
					fallbacks = fallbacks + 1
				end

				if on then
					NEW_STACKS[i], NEW_PERCENT[i], NEW_TIME[i], NEW_NAME[i] = false, false, false, g_name[KW_GROUP[i]]
				end
			else
				-- Stagger: also on enemies without buffs.
				local active, seconds_left = E_PROVIDER[i](unit)

				if active then
					on = true
					NEW_STACKS[i], NEW_PERCENT[i], NEW_NAME[i] = false, false, false
					NEW_TIME[i] = seconds_left or false
				end
			end

			if on then
				n = n + 1
				NEW_LIST[n] = i
			end
		end
	end

	local c = counters

	c.polls = c.polls + 1
	c.buffs_scanned = c.buffs_scanned + scanned
	c.fallbacks = c.fallbacks + fallbacks

	return commit(st, n)
end

Status.poll = poll

-- The list empties (categories off, or the post-kill hide), the signature stays, as 26.10.24's
-- table_clear(marker.debuffs) kept _debuff_sig: the next poll that finds the same effects reports
-- no visibility change, but the slots are written again.
local function clear(st)
	if st.n > 0 then
		st.n = 0
		st.dirty = true
	end
end

Status.clear = clear

-- A due poll tick: a poll while `combo` shows a category and there is a buff extension (without
-- one the last result stays, as 26.10.24 did), a clear when it shows none. Returns true when the
-- visibility signature changed. The caller counts the tick in st.polls.
function Status.step(st, ext, unit, combo)
	if combo > 0 then
		if ext then
			return poll(st, ext, unit, combo)
		end

		return false
	end

	clear(st)

	return false
end

-- ---------------------------------------------------------------------------
-- Presentation
-- ---------------------------------------------------------------------------

-- What Status.present returns: one shared record, valid until the next call, so a writer copies
-- its fields.
--   text        a cached string; "" draws no text
--   color       the icon's colour (and the text's with DoT numbers only), ARGB, read only
--   icon        a material path, or nil when DoT numbers only hides the icon
--   font_size   the text's size, capped where the text would break into two lines (present)
--   centered    true: the text is centred in the slot's box; false: right and bottom
--   wide        true: the text needs more than the slot's 25 units and gets the box 29 wide
--               (HealthbarsLayout.lua's Layout.TEXT_WIDE)
--   text_color  ARGB, read only
--   edge        true: the icon gets a thin dark edge (Status.EDGED)
local P = { text = "", color = WHITE, icon = false, font_size = DEFAULT_FONT_SIZE, centered = false, wide = false,
	text_color = YELLOW, edge = false }

local function texture_of(i)
	local textures = MOD.textures

	if textures then
		return textures[E_ID[i]]
	end

	return nil
end

-- What active entry i of `st` shows, with the resolved settings.
function Status.present(st, i)
	local text = text_of(st, i)
	local color = color_of(st, i)
	local p = P

	p.text, p.color, p.edge = text, color, Status.EDGED[i]

	if IS_DOT[i] then
		-- DoT numbers only: the number in the effect's colour instead of the icon, unless the DoT
		-- keeps its icon.
		local numbers_only = NUMBERS_ONLY and not (E_ALWAYS_ICON[i] or DOT_MODE[i] == "icon_only")

		p.font_size, p.centered = DOT_FONT, numbers_only

		if numbers_only then
			p.text_color, p.icon = color, nil
		else
			p.text_color, p.icon = YELLOW, texture_of(i)
		end
	else
		if CENTER[i] then
			p.font_size = #text >= 4 and CENTER_FONT_SIZE_LONG or CENTER_FONT_SIZE
			p.centered = true
		else
			local layout_mode = LAYOUT_MODE[i]

			p.font_size = (layout_mode == "stacks" or layout_mode == "time") and DEBUFF_FONT or DEFAULT_FONT_SIZE
			p.centered = false
		end

		p.text_color, p.icon = YELLOW, texture_of(i)
	end

	-- No text breaks into two lines. Per number of characters: the largest size that still fits the
	-- slot's 25 units, above which the text gets the box of 29, and the largest that fits that one. The
	-- engine breaks a text a little before the width it measures reaches the box ("88" at 21: 33.10 px in
	-- 33.33 [runtime, measured]), so the sizes come from those at which the widest texts still stayed on
	-- one line in the game, "88" at 20 and "~88" at 14: at 23 and 16 they need at most 28.75 and 28.57
	-- units. Those of four characters ("22.4", "~100") and five ("1000%") are from the glyphs' widths
	-- [inferred]. One character fits 25 at every size. At the default sizes only four characters in the
	-- debuffs' size (Brittleness's decimal stacks) and percentages from 1000% on change.
	local length, size = #text, p.font_size

	if length < 2 then
		p.wide = false
	elseif length == 2 then
		p.wide = size > 20

		if size > 23 then
			p.font_size = 23
		end
	elseif length == 3 then
		p.wide = size > 14

		if size > 16 then
			p.font_size = 16
		end
	elseif length == 4 then
		p.wide = size > 10

		if size > 12 then
			p.font_size = 12
		end
	else
		p.wide = size > 6

		if size > 8 then
			p.font_size = 8
		end
	end

	return p
end

-- The writer has written every active entry (placed or not): the shown baseline becomes what
-- this state shows now.
function Status.mark_shown(st)
	local shown_on, shown_text, shown_color, list = st.shown_on, st.shown_text, st.shown_color, st.list

	for i = 1, COUNT do
		shown_on[i] = false
	end

	local n = st.n

	for k = 1, n do
		local i = list[k]

		shown_on[i] = true
		shown_text[i] = text_of(st, i)
		shown_color[i] = color_of(st, i)
	end

	st.shown_n = n
	st.dirty = false
end

-- For a writer that rewrites only what changed (HealthbarsLayout.lua's Layout.write_overhead). When
-- the active entries are the ones shown (the same number, each shown: shown_on holds shown_n
-- entries, as only mark_shown and the three functions below set it), the shown baseline takes every
-- active entry's text and colour now, dirty is cleared, and it returns true: what mark_shown leaves
-- then. Otherwise false, and the caller writes everything and marks it as mark_shown does, which
-- also overwrites any value taken here.
function Status.remark_shown(st)
	local n = st.n

	if n ~= st.shown_n then
		return false
	end

	local shown_on, shown_text, shown_color, list = st.shown_on, st.shown_text, st.shown_color, st.list

	for k = 1, n do
		local i = list[k]

		if not shown_on[i] then
			return false
		end

		shown_text[i] = text_of(st, i)
		shown_color[i] = color_of(st, i)
	end

	st.dirty = false

	return true
end

-- For a writer that presents each active entry it writes through present_marked, at most once
-- each: unmark first, then present_marked per entry, then mark_unplaced, which marks the active
-- entries it did not present (a ninth debuff without a slot). Together they leave the shown baseline
-- as mark_shown does (Status.present's text and colour are text_of's and color_of's), without its
-- second text_of and color_of per entry.
function Status.unmark(st)
	local shown_on = st.shown_on

	for i = 1, COUNT do
		shown_on[i] = false
	end
end

function Status.present_marked(st, i)
	local p = Status.present(st, i)

	st.shown_on[i] = true
	st.shown_text[i] = p.text
	st.shown_color[i] = p.color

	return p
end

function Status.mark_unplaced(st)
	local shown_on, list, n = st.shown_on, st.list, st.n

	for k = 1, n do
		local i = list[k]

		if not shown_on[i] then
			shown_on[i] = true
			st.shown_text[i] = text_of(st, i)
			st.shown_color[i] = color_of(st, i)
		end
	end

	st.shown_n = n
	st.dirty = false
end

-- ---------------------------------------------------------------------------
-- Poll schedule
-- ---------------------------------------------------------------------------

-- Helpers for callers that tick a timer per state; the engine itself is schedule-agnostic. A
-- caller adds the frame's dt to st.timer and has a due tick when it reaches POLL_INTERVAL; the
-- schedule decides where a new state's timer starts (next_phase) and where a due tick leaves it
-- (wrap_timer).
--
-- "staggered" (the default): the k-th overhead state of this load starts at the golden-ratio phase
--   (k x 0.618...) mod 1 x POLL_INTERVAL, the first at 0, so markers created in the same frame
--   poll in different frames, at most 0.1 s after they are created. A due tick keeps the timer's
--   overshoot, so every state polls exactly every 0.1 s and the phases stay apart whatever the
--   frame times: a timer reset to 0 would fall back into step with the others under ordinary
--   frame-time jitter. After a frame of 0.2 s or more the overshoot is taken modulo the interval,
--   so a state polls at most once a frame and keeps its phase.
-- "legacy": every state starts at 0 and a due tick resets its timer to 0, the cadence of 26.10.24
--   (a poll every 7th frame at 60 fps, where 6 x 1/60 falls just short of 0.1). A development
--   switch for comparisons (Healthbars.lua's dev flag status_schedule, the offline bench's
--   schedule=legacy).
-- Boss states start at POLL_INTERVAL, so they poll in their first update with either schedule. The
-- schedule's state sits in a block, with its constants as literals: the main chunk holds 199 locals
-- there, one short of LuaJIT's limit of 200.
do
	local schedule = "staggered"
	-- Phases handed out by next_phase in this load (the staggered schedule only).
	local phases_given = 0

	-- A development switch, never saved. Returns false for an unknown schedule, which is ignored.
	function Status.set_schedule(name)
		if name ~= "staggered" and name ~= "legacy" then
			return false
		end

		schedule = name

		return true
	end

	-- The schedule in use.
	function Status.get_schedule()
		return schedule
	end

	-- The timer of a new overhead state.
	function Status.next_phase()
		if schedule == "legacy" then
			return 0
		end

		local k = phases_given

		phases_given = k + 1

		-- The golden ratio's fractional part.
		return k * 0.6180339887498949 % 1 * POLL_INTERVAL
	end

	-- The timer after a due tick (the timer has reached POLL_INTERVAL).
	function Status.wrap_timer(timer)
		if schedule == "legacy" then
			return 0
		end

		timer = timer - POLL_INTERVAL

		if timer >= POLL_INTERVAL then
			timer = timer % POLL_INTERVAL
		end

		return timer
	end
end

-- ---------------------------------------------------------------------------
-- Tooling
-- ---------------------------------------------------------------------------

-- Fills out[template_name] with the ids of the entries that read it (an array per name, in
-- registry order), whether its source counts or not, and returns out. Allocates; for tests and the
-- buff audit, not for a hot path.
function Status.tracked_templates(out)
	out = out or {}

	for s = 1, NUM_SOURCES do
		local name = S_NAME[s]
		local ids = out[name]

		if not ids then
			ids = {}
			out[name] = ids
		end

		ids[#ids + 1] = E_ID[S_ENTRY[s]]
	end

	return out
end

do
	local RULE_NAMES = { "stacks", "active", "rending", "strongest", "sources", "product", "compound", "keyword",
		"provider" }
	local OP_NAMES = { "add", "mul", "pow", "switch" }

	-- Fills out[1..n] with what each of the n compiled sources took from BuffTemplates, in registry
	-- order, and returns out: { id, name, rule, off = false or why it does not count }, and for a
	-- source that counts its cap and duration (seconds or false), its timing (the timer model's kind,
	-- interval, drain, short and pause, TIMER.values) and the fields its rule uses: per (a percent per
	-- stack for rending, strongest and sources; the value per stack for product's add), op (product),
	-- base (pow, compound), value (mul), tiers (switch: a copy of its values). Allocates; for the
	-- tests, the values tool and an in-game check through dt-cli.
	function Status.source_values(out)
		out = out or {}

		for s = 1, NUM_SOURCES do
			local i = S_ENTRY[s]
			local rule = E_RULE[i]
			local record = { id = E_ID[i], name = S_NAME[s], rule = RULE_NAMES[rule], off = S_OFF[s] }

			if not S_OFF[s] then
				record.cap, record.duration = S_CAP[s], S_DURATION[s]
				TIMER.values(s, record)

				if rule == R_RENDING or rule == R_STRONGEST or rule == R_SOURCES then
					record.per = S_PER[s]
				elseif rule == R_COMPOUND then
					record.base = S_BASE[s]
				elseif rule == R_PRODUCT then
					local op = S_OP[s]

					record.op = OP_NAMES[op]

					if op == OP_ADD then
						record.per = S_PER[s]
					elseif op == OP_POW then
						record.base = S_BASE[s]
					elseif op == OP_SWITCH then
						local tiers = {}

						for n = 1, #S_TIERS[s] do
							tiers[n] = S_TIERS[s][n]
						end

						record.tiers = tiers
					else
						record.value = S_VALUE[s]
					end
				end
			end

			out[s] = record
		end

		return out
	end
end

return Status
