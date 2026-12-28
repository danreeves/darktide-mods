--- Status engine of the DoT and debuff indicators: which ones an enemy has, their values, and what each one shows.
-- It knows nothing of widgets: HealthbarsLayout.lua places the indicators and the renderers draw them.
-- HealthbarsCore.lua loads it once and hands that instance on, as each mod:io_dofile would make a new engine.
-- It requires nothing: Status.init passes in what it needs, such as the game's buff templates for the values.
-- A poll makes no tables, and no strings once the text caches hold them. It keeps no buff or extension.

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
--- Offline tests that didn't load the game's table.lua may have no table.new, so they get plain tables.
local table_new = table.new or function()
	return {}
end

--- Seconds between two polls of a target.
local POLL_INTERVAL = 0.1
--- Most buffs read per poll. The list normally ends before, at its first nil.
local MAX_BUFFS = 512
local DEFAULT_FONT_SIZE = 14
--- Sizes of a centred debuff text, the second one from 4 characters on ("100%").
local CENTER_FONT_SIZE = 11
local CENTER_FONT_SIZE_LONG = 9

--- ARGB colours. The engine hands out these tables themselves, so nobody may write to them.
local WHITE = { 255, 255, 255, 255 }
local YELLOW = { 255, 255, 255, 0 }
local ORANGE = { 255, 255, 165, 0 }
local RED = { 255, 255, 0, 0 }
local MAGENTA = { 255, 255, 0, 255 }
local STAGGER_BLUE = { 255, 95, 152, 180 }
local BY_STACKS_OF_8 = { by = "stacks", le = { 2, WHITE, 4, YELLOW, 6, ORANGE }, default = RED }

Status.POLL_INTERVAL = POLL_INTERVAL

--- Unique to this load, so a caller can tell a state from before a hot reload and replace it.
local VERSION = {}

Status.VERSION = VERSION

--- Whether any indicator is enabled, by combo: (show_dots and 2 or 0) + (show_debuffs and 1 or 0). Filled by refresh.
-- An overhead state ticks while st.n > 0 or combo > 0 and (ANY[combo] or st.sig_n > 0). The last part is for a poll
-- that still has to report the indicators of its signature as gone.
local ANY = { [0] = false, false, false, false }

Status.ANY = ANY

--- Counters over the life of this load, for the benchmarks and tests. fallbacks: reads through a getter.
-- resolves is also the boss bars' settings key, so nothing may set it back while states of this load exist.
local counters = { polls = 0, buffs_scanned = 0, fallbacks = 0, resolves = 0, percent_formats = 0 }

Status.counters = counters

--- The indicators in placement order: the DoTs, then the debuffs. check_entry validates each entry.
-- id: name, and key of its icon in mod.textures. toggle: setting that enables it. relevance: only on some breeds.
-- rule: how combine() makes its value from its sources. stat: the stat they carry. sources: buff template names.
-- mode: { setting, default } of the display mode. text: text kind per mode, `_` for any other one.
-- layout: a debuff's font and alignment, `center` the mode that centres a small text.
-- dot_display: its "icon_only" keeps a DoT's icon with DoT numbers only. always_icon: every mode does.
-- time: what Time (s) counts, "window" (until its first source ends) or "drain" (until its last stack goes).
-- silent_at: stacks below the cap from which an applier renews the source without telling a client. From the appliers'
-- code, not from the templates.
-- own_ticks: a client counts its window by its copy's own ticks. Only for a source without hits.
-- warn: its icon can pulse before it ends, for an effect that loses everything at once. edge: a thin dark edge.
local REGISTRY = {
	{ id = "bleed", category = "dot", toggle = "bleed", rule = "stacks", sources = { { "bleed" } },
		mode = { "bleed_display", "stacks" },
		text = { stacks = "stacks", icon_only = "none", time = "time", _ = "stacks" },
		dot_display = { "bleed_display", "stacks" }, time = "drain", color = "bleed" },
	{ id = "chordclaw_bleed", category = "dot", toggle = "chordclaw_bleed", rule = "stacks",
		sources = { { "bleed_long" } },
		mode = { "chordclaw_bleed_display", "stacks" }, text = { stacks = "stacks", time = "time", _ = "stacks" },
		time = "drain", color = "chordclaw_bleed" },
	-- Other effects share its burning keyword, so only flamer_assault counts. Its appliers renew it at their own maxima,
	-- one from 1 stack on, without telling a client, whose Time (s) therefore always counts from hits.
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
	-- Its window and interval are both 1 s, so the first stack goes right at the window's end. A client that counted a
	-- whole interval after it would show one second too many (own_ticks).
	{ id = "sanctification", category = "dot", toggle = "sanctification", rule = "stacks", sources = { { "holy" } },
		mode = { "sanctification_display", "stacks" },
		text = { stacks = "stacks", time = "time", icon_only = "none", _ = "stacks" },
		dot_display = { "sanctification_display", "stacks" }, time = "drain", own_ticks = true, edge = true,
		color = "sanctification" },
	-- The blessings renew it only from 3 stacks on. But 1, as for Burn: a client's copy of another player's lacks the
	-- multiplier of its duration, so a client always counts from hits.
	{ id = "warpfire", category = "dot", toggle = "warpfire", rule = "stacks", sources = { { "warp_fire" } },
		mode = { "warpfire_display", "stacks" }, text = { stacks = "stacks", time = "time", _ = "stacks" },
		time = "drain", silent_at = { warp_fire = 1 }, color = "warpfire" },
	-- exploding_toxin_interval_buff has no toxin keyword, so only its name finds it. No hit tells a client of some
	-- renewals (Hive Scum's), so its time can be up to 2.6 s too short.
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
			-- It lasts until the enemy dies, so with only this one Time (s) shows no number.
			{ "hordes_buff_grenade_explosion_applies_rending_debuff_effect" },
			-- Hive Scum's Crack Shot and Structural Damage, which no talent tree places (1.14.2).
			{ "broker_passive_ranged_apply_brittleness_stack" }, { "broker_passive_melee_apply_brittleness_stack" },
		},
		mode = { "brittleness_indicator_display", "icon_text" },
		text = { stacks = "decimal", icon_text = "percent", icon_only = "none", time = "time", _ = "none" },
		-- The combat sword p2's special has a maximum of 1 and renews at it without telling a client.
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
			-- Enfeeble: each of its three templates multiplies, as in the game.
			{ "psyker_protectorate_spread_chain_lightning_interval_improved" },
			{ "psyker_protectorate_spread_charged_chain_lightning_interval_improved" },
			{ "psyker_heavy_swings_shock_improved" },
			-- Remote Detonation's shock.
			{ "adamant_whistle_electrocution" },
			-- Icon of Purity: x1.15, or x1.30 near the banner. A client's copy doesn't know the banner, so x1.15 there.
			{ "dauntless_ability_banner_vs_monsters_damage_taken_multiplier" },
		},
		mode = { "damage_taken_display", "icon_text" },
		text = { icon_text = "percent", icon_only = "none", _ = "none" },
		layout = { "damage_taken_display", "icon_text", center = "icon_text" },
		-- The bias absorbs float error: Soften Them Up alone gives 14.999999999999991 %, which must reach 15.
		color = { by = "percent", bias = 1e-6, ge = { 60, MAGENTA, 45, RED, 30, ORANGE, 15, YELLOW }, default = WHITE } },
	-- The two defaults differ, as in older versions: an unset display shows its text, but not centred.
	{ id = "melee_damage_taken", category = "debuff", toggle = "melee_damage_taken", rule = "sources",
		stat = "melee_damage_taken_modifier",
		sources = { { "ogryn_staggering_damage_taken_increase" }, { "adamant_staggering_enemies_take_more_damage" } },
		mode = { "melee_damage_taken_display", "icon_text" },
		text = { icon_text = "percent", icon_only = "none", _ = "none" },
		layout = { "melee_damage_taken_display", "icon_only", center = "icon_text" },
		color = { by = "stacks", ge = { 2, RED }, default = WHITE } },
	-- Its stat only counts while the enemy is staggered, but the indicator always shows it.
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
	-- Keyword rules read the buff extension's active keywords instead of sources.
	{ id = "electrocuted", category = "debuff", toggle = "electrocuted", rule = "keyword",
		keyword_group = "electrocuted", text = { _ = "none" }, color = "electrocuted" },
	{ id = "weapon_malfunction", category = "debuff", toggle = "weapon_malfunction", relevance = "malfunction_breeds",
		rule = "keyword", keyword = "weapon_malfunction", text = { _ = "none" }, color = "weapon_malfunction" },
}

Status.DEFAULT_REGISTRY = REGISTRY

--- Armour types Brittleness applies to: Flak, Carapace, Maniac and Unyielding.
local ARMOURED = { armored = true, super_armor = true, berserker = true, resistant = true }

--- Breeds whose guns Weapon Malfunction jams.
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
--- How a product source counts: added per stack, multiplied once or per stack, or by the value its template picks.
local OP_ADD, OP_MUL, OP_POW, OP_SWITCH = 1, 2, 3, 4
local TEXT_KINDS = { stacks = 1, none = 2, percent = 3, time = 4, decimal = 5 }
local K_STACKS, K_NONE, K_PERCENT, K_TIME = 1, 2, 3, 4
local C_MOD, C_CONST, C_LADDER = 1, 2, 3
local REL_NONE, REL_ARMOURED, REL_MALFUNCTION = 0, 1, 2
local RELEVANCES = { armoured = REL_ARMOURED, malfunction_breeds = REL_MALFUNCTION }

local SETTING, MOD, LOG, STRICT

local COUNT, NUM_SOURCES, NUM_GROUPS = 0, 0, 0

--- The compiled registry: E_, C_ (colours) and KW_ (keywords) by entry, S_ by source, GROUP_ by keyword group.
local E_ID, IS_DOT, VALID, E_TOGGLE, E_RELEVANCE, E_RULE, E_FIRST, E_LAST = {}, {}, {}, {}, {}, {}, {}, {}
local E_MAX_PERCENT, E_PER_STACK, E_MAX_STACKS, E_MIN_PERCENT = {}, {}, {}, {}
local E_STATS, E_LIVE = {}, {}
local E_MODE_SETTING, E_MODE_DEFAULT, E_TEXT = {}, {}, {}
local E_LAYOUT_SETTING, E_LAYOUT_DEFAULT, E_LAYOUT_CENTER = {}, {}, {}
local E_DOT_SETTING, E_DOT_DEFAULT, E_ALWAYS_ICON = {}, {}, {}
local E_PROVIDER, KW_LIST, KW_N, KW_GROUP = {}, {}, {}, {}
local C_KIND, C_KEY, C_BY_PERCENT, C_BIAS, C_GE, C_STEPS, C_N, C_DEFAULT = {}, {}, {}, {}, {}, {}, {}, {}

--- By source, set by compile_sources and derive_source. S_OFF: why it doesn't count, or false. S_CAP: most stacks
-- counted. S_PER: percent per stack, for product the value. S_BASE: base of a power. S_VALUE: a multiplier that counts
-- once. S_DURATION: seconds, or false. S_TIERS, S_SWITCH_FUNC: a switch's values, and the template's function that
-- returns the index of one.
local S_ENTRY, S_NAME, S_OFF, S_OP, S_PER, S_BASE = {}, {}, {}, {}, {}, {}
local S_CAP, S_VALUE, S_DURATION, S_TIERS, S_SWITCH_FUNC = {}, {}, {}, {}, {}

local GROUP_LOOKUP, GROUP_BIT = {}, {}

--- Which entries apply to a breed, by its name, shared by its states. NO_RELEVANCE is for a state without a breed.
local RELEVANCE = {}
local NO_RELEVANCE = {}

--- The keyword groups of a template's constant keywords as a bit mask, by template name, learnt once.
local KW_MASK = {}

--- Scratch that all polls share, as they never nest. A source or entry only counts when its stamp is this poll's GEN,
-- so a poll only has to clear G_NAME. S_TIER_NOW: the value a switch source has now.
local GEN = 0
local S_GEN, S_STACKS, S_TIER_NOW, E_HIT = {}, {}, {}, {}
local G_NAME = {}
local NEW_LIST, NEW_STACKS, NEW_PERCENT, NEW_TIME, NEW_NAME = {}, {}, {}, {}, {}

--- The settings, resolved by Status.refresh for this key.
local resolved_revision, resolved_full_debug
local ENABLED, MODE, TEXT_KIND, WANT_TIME, LAYOUT_MODE, CENTER, DOT_MODE = {}, {}, {}, {}, {}, {}, {}
--- What the scan reads of a source's buff besides its stacks: false nothing, 1 its time, 2 its switch's value.
local S_WANT = {}
--- Per combo 1 to 3: the enabled entries in registry order, and the route from a template name to its first source.
-- ROUTE_NEXT leads to the next source with the same name, or false. P_LIST: only the provider entries (Stagger).
-- WANT_NAMES: whether a keyword entry is among them, so that a poll looks for the buff with its keyword.
local LIST, LIST_N, ROUTE, ROUTE_NEXT, WANT_NAMES = {}, {}, {}, {}, {}
local P_LIST, P_N = {}, {}
local ROUTE_TAIL = {}
local DOT_FONT, DEBUFF_FONT, NUMBERS_ONLY = DEFAULT_FONT_SIZE, DEFAULT_FONT_SIZE, false

--- Whether check_extension and check_buff ran since Status.init, and what they turned off.
local EXT_CHECKED, BUFF_CHECKED = false, false
local BUFFS_OFF, PROGRESS_OFF, KEYWORDS_OFF, SWITCH_OFF = false, false, false, false

--- Each value's text, made once. INT_TEXT also holds an estimate's text, under its seconds as a negative key.
local INT_TEXT, PERCENT_TEXT, DECIMAL_TEXT = {}, {}, {}

--- What Time (s) counts, in gameplay time. A window (an effect that ends whole) has its progress x its duration left.
-- A drain (a DoT that loses a stack per interval) loses its first stack at the first tick after its window, and every
-- further one an interval later.
-- A client's copy of a buff starts when its message arrives, and no message tells of a renewal at the stack cap or at
-- an applier's own maximum. So the copy runs short, or long after a hot join. From that stack count on (the silent
-- point) a client counts from the hits it sees (HealthbarsRenewals.lua) and gives an estimate, or an unknown time. A
-- drain is at best an estimate there, as a client doesn't see the server's ticks.
-- st.time[i]: false no time, true unknown ("?"), a number exact seconds, a negative one an estimate ("~7"). Never 0.
-- In a block, as the main chunk is close to Lua's 200 locals. While it runs, its locals count towards them too, so it
-- has to stay above most of the main chunk's.
local read_time, combine_time, TIMER

do
	--- Seconds of latency jitter that a client allows a drain's next removal beyond its interval.
	local REMOVAL_SLACK = 0.4
	--- Seconds for which a client's window that has run out is still about to end, not unknown: jitter between the buff
	-- messages, and appliers that start a buff up to 0.3 s ahead.
	local RUN_OUT = 0.6
	--- Seconds before a window's end in which a copy's own tick still counts as the one that takes the first stack.
	-- One hit's stacks come as one message each, so the window can end a frame after that tick.
	local TICK_SLACK = 0.05
	--- Per entry: its kind of time (0 none, 1 window, 2 drain), its silent_at or false, and its own_ticks.
	local E_TIME_KIND, E_SILENT_AT, E_OWN_TICKS = {}, {}, {}
	--- Per entry: its source when it has only one and that gives a time, else false.
	local E_SOLO = {}
	--- Per entry its warn, and the W_N entries with it that have a time.
	local E_WARN, W_LIST, W_N = {}, {}, 0
	--- Per source: its kind of time, its interval in seconds or false, whether it can pause, and its silent point.
	local S_KIND, S_INTERVAL, S_PAUSE, S_SILENT = {}, {}, {}, {}
	--- Per source, for a client: its slot in the states' hits or false, how many seconds after its window its removal
	-- stays expected (false for a drain of several stacks), and own_ticks.
	local S_SLOT, S_RUN_OUT, S_OWN_TICKS = {}, {}, {}
	--- Per source: whether read_time may read the progress field, and whose duration() it may compute from fields:
	-- 1 Buff's, 2 IntervalBuff's, false for none, so it calls the method.
	local S_RAWP, S_INLINE = {}, {}
	--- Per source, from read_time in this poll: its seconds, the least an estimated window lasts, and their class
	-- (0 none, 1 exact, 2 estimate, 3 unknown).
	local S_LEFT, S_FLOOR, S_Q = {}, {}, {}
	--- The last poll that read a timed source, whether by the host's rules, and its gameplay time (nil until it's read).
	local T_GEN, T_SERVER, T_NOW = 0, false, nil
	--- The gameplay clock, the peer Status.set_peer chose, and until when a client's copy may have come with a hot join.
	local CLOCK, PEER, JOIN_UNTIL = nil, nil, false
	--- Seconds after a client's hot-join mark in which a copy still counts as the join's.
	local JOIN_GRACE = 2
	--- Whether a time that is wanted now counts from hits.
	local HITS_WANTED = false

	--- Logs a message if Status.init got a log function.
	-- string: message
	local function report(message)
		if LOG then
			LOG(message)
		end
	end

	--- What the rest of the file needs of the timer model.
	TIMER = {
		-- Each logged once per load: a buff without duration(), a host's drain without its tick fields, no _is_server.
		duration_fallback = false,
		ticks_off = false,
		peer_unknown = false,
		-- Slots of the sources with hits by template name, and their number.
		slot_of = {},
		slots = 0,
		-- What an estimate's text starts with: "~", or "" when the player turned it off.
		prefix = "~",
	}

	--- Returns this poll's gameplay time, read once.
	-- treturn: number seconds, or false without a clock
	local function poll_time()
		local now = T_NOW

		if now == nil then
			local clock = CLOCK

			now = clock and clock() or false
			T_NOW = now
		end

		return now
	end

	--- Reads the time of a source's buff into S_Q, S_LEFT and S_FLOOR.
	-- It takes the progress and the duration from the buff's fields where the game's methods would return the same.
	-- tab: st target's state
	-- tab: ext buff extension
	-- tab: buff the source's buff
	-- int: s source index
	-- int: stacks the buff's stacks
	-- int: gen this poll's generation
	-- treturn: int 1 when it read the progress field for want of the method, which the poll counts as a fallback, else 0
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
			local window = progress * duration
			local least = window
			local slot, silent, join = S_SLOT[s], stacks >= S_SILENT[s], JOIN_UNTIL
			local kind, start = S_KIND[s], buff._start_time
			local joined, hit = join and start and start <= join, false
			-- Until when a removal keeps the hits after it from counting, or false.
			local wait = false

			if slot then
				-- Another start is a new copy or a stack gained, fewer stacks a removal.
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

			-- Below the silent point every renewal is a stack gained, so only a window that has run out needs its hit.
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
				-- Unknown once its removal is overdue, as a renewal went unseen.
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
					local first, now = buff._next_interval_t, poll_time()
					-- An owner's multiplier can end the window between two ticks: then none is near its end.
					local slack = duration % interval == 0 and TICK_SLACK or 0

					if window <= slack then
						-- The tick at its end may have fired already.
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
				-- A hit just after the start is the stack's own, read after its message, so that window stays exact.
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

	--- Returns an entry's time from the sources that read_time read in this poll.
	-- A drain entry lasts as long as its last source, any other as its first one. The short paths for a single source
	-- (E_SOLO) make the same tests as the loops, so change both together.
	-- int: i entry index
	-- int: gen this poll's generation
	-- treturn: param false (none), true (unknown), seconds, or an estimate's seconds negated
	function combine_time(i, gen)
		if T_GEN ~= gen then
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

		-- An estimated source can end as early as its floor. So an exact window counts only if it ends no later than
		-- that. Else the soonest time of all is an estimate.
		if best ~= math_huge and best <= least then
			return best
		end

		if best < soonest then
			soonest = best
		end

		return soonest ~= math_huge and -soonest
	end

	--- Reads a registry entry's timing: its kind of time, silent points, own ticks and warning.
	-- int: i entry index
	-- tab: entry registry entry
	-- bool: valid whether check_entry accepted it
	function TIMER.entry(i, entry, valid)
		local time = valid and entry.time

		E_TIME_KIND[i] = time == "window" and 1 or time == "drain" and 2 or 0
		E_SILENT_AT[i] = valid and entry.silent_at or false
		E_OWN_TICKS[i] = valid and entry.own_ticks == true
		E_WARN[i] = valid and entry.warn == true
	end

	--- Reads a source's timing from its template, once S_DURATION and its entry's timing are set.
	-- In a drain entry, a source that doesn't lose a stack per interval gives no time and is logged.
	-- int: s source index
	-- int: i entry index
	-- string: name buff template name
	-- ?tab: template buff template, nil for a source that doesn't count
	function TIMER.source(s, i, name, template)
		local interval = template and template.interval
		local duration = template and S_DURATION[s]
		local kind = duration and E_TIME_KIND[i] or 0

		if type(interval) == "table" then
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
		-- Classes other than Buff and IntervalBuff, such as proc buffs, may override the methods read_time replaces.
		local class_name = template and template.class_name
		local own = class_name == "buff" or class_name == "interval_buff"

		S_RAWP[s] = own and not template.duration_func and not template.inverse_duration_progress
		S_INLINE[s] = own and duration and not template.duration_per_stack and (class_name == "buff" and 1 or 2) or
			false
		S_PAUSE[s] = template ~= nil and template.conditional_infinite_duration_func ~= nil
		-- At its cap an application renews the buff without telling a client, so that is the silent point by default.
		local cap = template ~= nil and (template.max_stacks_cap or template.max_stacks) or false

		S_SILENT[s] = template ~= nil and silent_at and silent_at[name] or cap
		S_SLOT[s] = kind > 0 and TIMER.slot_of[name] or false
		S_RUN_OUT[s] = kind == 1 and RUN_OUT or kind == 2 and cap == 1 and interval + REMOVAL_SLACK
		S_OWN_TICKS[s] = kind == 2 and E_OWN_TICKS[i]
	end

	--- Sizes the per-poll arrays, resets the flags of missing fields and finds E_SOLO and W_LIST for a new compile.
	-- int: sources number of sources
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

	--- Resolves for Status.refresh which times and switch values a poll reads, and the settings of the timers.
	-- The warning before an effect's end needs its time in every display mode, but doesn't change its text.
	function TIMER.resolve()
		local prefix = SETTING("show_time_estimate_symbol") == false and "" or "~"

		if prefix ~= TIMER.prefix then
			TIMER.prefix = prefix
			table_clear(INT_TEXT)
		end

		HITS_WANTED = false

		for i = 1, COUNT do
			WANT_TIME[i] = TEXT_KIND[i] == K_TIME and not (PROGRESS_OFF and E_RULE[i] < R_KEYWORD)
		end

		-- Checked, as polls compare it with times and a settings file edited by hand may hold anything.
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

	--- Returns whether at least half of Brittleness's percentage goes within some seconds, from the last poll's sources.
	-- Its time is that of the first source to end, which may hold only a small part of the percentage.
	-- int: i entry index
	-- number: within seconds
	-- treturn: bool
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

	--- Starts or stops the warning pulse of each icon whose effect is about to end. An unknown time never warns.
	-- Call it right after this state's poll or clear, as it reads the last poll's sources, while Status.warn_within is a
	-- number or st.warned is true.
	-- tab: st target's state
	-- number: t the HUD's time, from which the renderers count a new pulse
	function Status.warn_step(st, t)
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

	--- Writes a source's timing into its record for Status.source_values.
	-- int: s source index
	-- tab: out record
	function TIMER.values(s, out)
		local kind = S_KIND[s]

		out.kind = kind == 1 and "window" or kind == 2 and "drain" or false
		out.interval, out.pause, out.silent = S_INTERVAL[s], S_PAUSE[s], S_SILENT[s]
	end

	--- Sets the gameplay clock. Without one a host's drain is an estimate, and no hit counts.
	-- ?func: clock returns the gameplay time in seconds, or nil
	function Status.set_clock(clock)
		CLOCK = clock or nil
	end

	--- Chooses whose rules Time (s) follows, for tests. It is never saved.
	-- ?string: name "host", "client", or nil for each buff extension's own side
	-- treturn: bool false for any other name, which is ignored
	function Status.set_peer(name)
		if name ~= nil and name ~= "host" and name ~= "client" then
			return false
		end

		PEER = name

		return true
	end

	--- Returns the gameplay time for this frame's attack reports while a timer counts from hits.
	-- A host needs no hits, as its buffs hold every start.
	-- bool: is_server whether this peer is the host, unless Status.set_peer chose
	-- treturn: ?number seconds, nil while no timer needs the reports or without a clock
	function Status.report_time(is_server)
		if HITS_WANTED and (PEER or is_server and "host" or "client") == "client" and CLOCK then
			return CLOCK()
		end

		return nil
	end

	--- Marks a client's hot join: a copy that started up to JOIN_GRACE after it doesn't tell when its buff started.
	-- param: t gameplay time of its game session's first HUD, or false (a host, or a session not yet marked)
	function Status.set_join_anchor(t)
		JOIN_UNTIL = type(t) == "number" and t + JOIN_GRACE or false
	end
end

--- Returns a new array of one repeated value.
-- int: n length
-- param: value
-- treturn: tab
local function filled(n, value)
	local array = table_new(n, 0)

	for i = 1, n do
		array[i] = value
	end

	return array
end

--- Returns a new array with false for every entry.
-- treturn: tab
local function new_array()
	return filled(COUNT, false)
end

--- Returns the keywords that make a keyword entry active, as a set.
-- tab: entry registry entry
-- ?tab: buff_settings the game's BuffSettings
-- treturn: ?tab nil when the game doesn't have them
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

--- Returns whether a value is an ARGB colour.
-- param: value
-- treturn: bool
local function is_color(value)
	return type(value) == "table" and type(value[1]) == "number" and type(value[2]) == "number" and
		type(value[3]) == "number" and type(value[4]) == "number"
end

--- Returns why a registry entry can't be compiled.
-- param: entry registry entry
-- tab: ids ids of the entries before it
-- tab: providers provider functions by name
-- ?tab: buff_settings the game's BuffSettings
-- treturn: ?string problem, nil for a valid entry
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

		for mode, kind in pairs(text) do
			if kind == "time" then
				return "the product rule has no Time (s), but mode " .. tostring(mode) .. " shows it"
			end
		end
	elseif type(stat) ~= "string" then
		return "stat is not a stat name"
	end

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

--- Makes fresh per-entry and per-source tables.
-- compile() is split into parts like this one, each under LuaJIT's 60 upvalues per function.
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

--- Compiles an entry's own fields. An invalid one keeps its id and category, but is never enabled.
-- int: i entry index
-- tab: entry registry entry
-- bool: valid whether check_entry accepted it
-- tab: providers provider functions by name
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

--- Compiles an entry's colour.
-- int: i entry index
-- param: color mod.colors key, ARGB colour or ladder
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

--- Compiles a keyword entry's keywords and its group, shared by entries with the same group or keyword.
-- int: i entry index
-- tab: entry registry entry
-- ?tab: buff_settings the game's BuffSettings
-- tab: group_of_key group numbers so far, added to here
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

-- In a block, as the main chunk is close to Lua's 200 locals.
local compile_sources

do
	local table_concat = table.concat
	--- BuffSettings.stat_buff_types of the stats a source can carry.
	local ADDITIVE, MULTIPLICATIVE = "additive_multiplier", "multiplicative_multiplier"

	--- Finds the first of some stats that a template carries, and its value.
	-- A conditional stat counts as if its condition held. A switch has a list of values, 1 where it lacks the stat.
	-- tab: template buff template
	-- tab: stats stat names
	-- treturn: ?string stat name, nil when it carries none
	-- treturn: ?number value, nil for a switch
	-- treturn: ?tab a switch's values (conditional_switch_stat_buffs)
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

	--- Reads a buff source's value, stack cap and duration from its template.
	-- A value counts once per stack, up to max_stat_stacks or max_stacks, as in the game. A buff can have more stacks, as
	-- externally controlled ones ignore max_stacks_cap.
	-- int: s source index
	-- int: i entry index
	-- string: name buff template name
	-- tab: templates the game's BuffTemplates
	-- ?tab: stat_types BuffSettings.stat_buff_types
	-- treturn: ?string why the source doesn't count, nil when it does
	local function derive_source(s, i, name, templates, stat_types)
		local template = rawget(templates, name)

		if type(template) ~= "table" then
			return "it is not in BuffTemplates"
		end

		local max_stacks = template.max_stacks
		local cap = template.max_stat_stacks or max_stacks

		if type(max_stacks) ~= "number" or max_stacks < 1 then
			-- The game counts such a buff once per instance, which a poll can't, as it stamps a source only once.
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

				-- Not value - 1, as 1.06 - 1 isn't 0.06 in doubles.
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

	local NO_TEMPLATES = "BuffTemplates is missing"

	--- Compiles an entry's sources. One that doesn't count is logged and never routed, so no poll stamps it.
	-- int: i entry index
	-- tab: entry registry entry
	-- ?tab: templates the game's BuffTemplates
	-- ?tab: stat_types BuffSettings.stat_buff_types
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

--- Makes the poll scratch, the resolved settings and the caches for the compiled registry.
-- int: count number of entries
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

--- Compiles a registry. An invalid entry is logged and stays off, or raises in strict mode.
-- tab: registry
-- tab: providers provider functions by name
-- ?tab: buff_settings the game's BuffSettings
-- ?tab: templates the game's BuffTemplates
local function compile(registry, providers, buff_settings, templates)
	local count = #registry
	local ids, group_of_key = {}, {}
	local stat_types = type(buff_settings) == "table" and rawget(buff_settings, "stat_buff_types") or nil

	COUNT = count
	new_compiled_tables()
	-- By entry. A field, as this file has no local to spare.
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

--- Sets up the engine, before anything polls or presents.
-- Required: setting(id), and mod, whose textures and colors are read at every use, as Healthbars.lua replaces colors.
-- Optional: buff_settings, buff_templates (without it every buff source is off), time() (the gameplay clock), renewals
-- (HealthbarsRenewals.lua), log(message) and providers, whose stagger(unit) returns active, seconds_left.
-- For tests: strict raises on an invalid entry, registry replaces the built-in one.
-- tab: deps
-- treturn: tab Status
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

--- Resolves the settings when the key (revision, full_debug) has changed. Call it before every poll or present.
-- Every caller must pass the same key, as two different ones in a frame would resolve twice a frame.
-- int: revision settings revision
-- bool: full_debug whether the Psykhanium shows every indicator, which changes without a revision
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

--- Returns which entries apply to a breed, from the cache by breed name.
-- ?tab: breed
-- treturn: tab a flag per entry, shared, so read only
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

--- Makes a target's state, which its caller keeps.
-- list[1..n]: the active entries. The visibility signature is sig_n, list, on, stacks, name and sig_percent.
-- percent, time: from the last poll, time as combine_time returns it. warn: HUD time its icon pulses from, or false.
-- Per slot of HealthbarsRenewals.lua, for a client, in gameplay time: hits (the last that renewed the source), seen_n
-- and seen_start (stacks and start at the last poll) and hit_wait (until when a removal keeps hits from counting).
-- dirty, shown_*: whether the slots are out of date, what they show. applied_*, boss_stamp, warn_slot: the writers'.
-- ?tab: breed
-- number: timer where the caller's poll timer starts, in seconds
-- treturn: tab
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

--- Makes a state of this load as new for another target, without allocating once the breed's relevance exists.
-- tab: st state to reuse
-- ?tab: breed nil for a released state, which then keeps nothing of its target
-- number: timer where the caller's poll timer starts, in seconds
-- treturn: tab st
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

--- Returns a number's cached text.
-- number: value
-- treturn: string
local function int_text(value)
	local text = INT_TEXT[value]

	if text == nil then
		text = tostring(value)
		INT_TEXT[value] = text
	end

	return text
end

--- Returns the text an entry shows, from the last poll and its display mode.
-- tab: st target's state
-- int: i entry index
-- treturn: string a cached one, "" for no text and "?" for an unknown time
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

--- Returns the colour an entry shows, from the last poll.
-- tab: st target's state
-- int: i entry index
-- treturn: tab ARGB, read only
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

--- Learns which keyword groups a template's constant keywords belong to.
-- tab: buff a buff of that template
-- string: name buff template name
-- treturn: int bit mask, also kept in KW_MASK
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

--- Combines a buff entry's sources from this poll into NEW_STACKS, NEW_PERCENT, NEW_TIME and NEW_NAME.
-- int: i entry index
-- int: gen this poll's generation
-- treturn: bool whether the entry is active
local function combine(i, gen)
	local rule = E_RULE[i]
	local first, last = E_FIRST[i], E_LAST[i]
	local s_gen, s_stacks = S_GEN, S_STACKS

	if rule <= R_ACTIVE then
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
		-- Brittleness: the sources' percents, capped. Its stacks are that percent in units of percent_per_stack.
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
		-- Skullcrusher, Thunderstrike: the source with the most stacks. The first wins a tie.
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
		-- Melee damage taken: its stacks are the number of sources present.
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
		-- Increased damage taken: all additions first, then the multipliers in list order.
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
		-- Empyric Shock (compound): its multiplier to the power of its stacks.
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

--- Returns whether two percents print alike, so that float noise isn't a visibility change.
-- Only values within 1e-9 of each other can, so only those are formatted.
-- param: a percent or false
-- param: b percent or false
-- treturn: bool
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

--- Takes over a poll's active list, NEW_LIST[1..n], and marks the state dirty when its slots would show something else.
-- The visibility signature leaves the times out. Whatever else a slot shows must go into text_of or color_of, mark the
-- state dirty itself as Status.warn_step does, or be part of the writers' key (applied_revision, applied_label_row).
-- tab: st target's state
-- int: n number of active entries
-- treturn: bool whether the visibility signature changed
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

local BUFFS_OFF_TEXT = "the DoT and debuff indicators that read buffs are off"
local KEYWORDS_OFF_TEXT = "the keyword indicators (Electrocuted, Weapon Malfunction) are off"
local SWITCH_OFF_TEXT = "a buff whose value switches counts its first value (the Icon of Purity x1.15)"

--- Logs a message if Status.init got a log function.
-- string: message
local function report(message)
	if LOG then
		LOG(message)
	end
end

--- Returns whether a value can be read from its raw field or else through its getter. Logs a missing field.
-- param: value what the field holds
-- param: method the getter
-- string: owner object with the field, for the log
-- string: field name for the log
-- string: getter name for the log
-- string: consequence what is off without both, for the log
-- treturn: bool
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

--- A key no refresh has, so the next one resolves.
local RESOLVE_AGAIN = {}

--- Resolves the settings again with the same key, after the field check turned something off.
local function resolve_again()
	local revision, full_debug = resolved_revision, resolved_full_debug

	resolved_revision = RESOLVE_AGAIN
	Status.refresh(revision, full_debug)
end

--- Checks once per load the private fields a poll reads of the buff extension, as a game patch could rename them.
-- A missing field is read through its getter from then on. Without both, what needs it is turned off.
-- tab: ext buff extension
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

--- Checks once per load the private fields a poll reads of a buff, as all buffs share the Buff class.
-- tab: buff the first buff found
local function check_buff(buff)
	BUFF_CHECKED = true

	local context = buff._template_context
	local name_ok = readable(buff._template_name, buff.template_name, "buff", "_template_name", "template_name()",
		BUFFS_OFF_TEXT)
	local template_ok = readable(buff._template, buff.template, "buff", "_template", "template()", BUFFS_OFF_TEXT)
	local stacks_ok = readable(context ~= nil and context.stack_count or nil, buff.stack_count, "buff",
		"_template_context.stack_count", "stack_count()", BUFFS_OFF_TEXT)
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

--- Returns what the field checks have looked at, found missing and turned off, for the tests.
-- treturn: tab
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

--- Polls a target: one pass over its buffs, then the enabled entries in registry order. Status.refresh must have run.
-- It reads raw fields and calls the getter for a missing one, which fallbacks counts.
-- tab: st target's state
-- tab: ext the unit's buff extension
-- param: unit
-- int: combo categories to show, 1 to 3 as for Status.ANY
-- treturn: bool whether the visibility signature changed
local function poll(st, ext, unit, combo)
	local gen = GEN + 1

	GEN = gen

	if not EXT_CHECKED then
		check_extension(ext)
	end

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
		-- Without a buff or an active keyword only the provider entries (Stagger) can be on.
		local quiet = true

		if WANT_NAMES[combo] then
			local keywords = ext._keywords

			quiet = keywords ~= nil and next(keywords) == nil
		end

		if quiet then
			local p_list, relevance = P_LIST[combo], st.relevance
			local n = 0

			-- Keep this the same as the provider branch of the entry loop below.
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

			-- As commit(st, 0) with an empty signature, where only the shown baseline can move.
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
								fallbacks = fallbacks + s_read(st, ext, buff, s, stacks, gen)
							else
								-- A client's copy has no source_unit, so there the function picks the first value.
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

--- Empties the active list but keeps the visibility signature, so the same effects found again are no change of it.
-- tab: st target's state
local function clear(st)
	if st.n > 0 then
		st.n = 0
		st.dirty = true
	end
end

Status.clear = clear

--- Runs a due poll tick: a poll, or a clear when combo shows no category. Without an extension the last result stays.
-- tab: st target's state
-- ?tab: ext the unit's buff extension
-- param: unit
-- int: combo categories to show, 0 to 3 as for Status.ANY
-- treturn: bool whether the visibility signature changed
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

--- The one record that Status.present returns, valid until its next call, so a writer copies its fields.
-- icon: material path, nil when DoT numbers only hides it. text: "" draws none. centered: else right and bottom.
-- wide: the text needs the wider box of Layout.TEXT_WIDE. Colours are read only.
local P = { text = "", color = WHITE, icon = false, font_size = DEFAULT_FONT_SIZE, centered = false, wide = false,
	text_color = YELLOW, edge = false }

--- Returns an entry's icon.
-- int: i entry index
-- treturn: ?string material path
local function texture_of(i)
	local textures = MOD.textures

	if textures then
		return textures[E_ID[i]]
	end

	return nil
end

--- Returns what an active entry shows with the resolved settings.
-- tab: st target's state
-- int: i entry index
-- treturn: tab P, shared by every call
function Status.present(st, i)
	local text = text_of(st, i)
	local color = color_of(st, i)
	local p = P

	p.text, p.color, p.edge = text, color, Status.EDGED[i]

	if IS_DOT[i] then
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

	-- No text may break into two lines. Per number of characters: the largest size that fits the slot's 25 units, above
	-- which it gets the box of 29, and the largest that fits that one. Measured in the game, from four characters on
	-- worked out from the glyphs' widths.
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

--- Marks every active entry as written, placed or not: the slots now show what the state does.
-- tab: st target's state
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

--- Marks the texts and colours as written, for a writer that rewrites only what changed.
-- Works only while the active entries are the ones shown. Else the caller writes everything and marks it.
-- tab: st target's state
-- treturn: bool whether it did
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

--- Starts a full write that presents its entries through present_marked and ends with mark_unplaced.
-- Together they do what mark_shown does, without working out each text and colour twice.
-- tab: st target's state
function Status.unmark(st)
	local shown_on = st.shown_on

	for i = 1, COUNT do
		shown_on[i] = false
	end
end

--- Presents an active entry and marks it as written, at most once per entry and write.
-- tab: st target's state
-- int: i entry index
-- treturn: tab P, shared by every call
function Status.present_marked(st, i)
	local p = Status.present(st, i)

	st.shown_on[i] = true
	st.shown_text[i] = p.text
	st.shown_color[i] = p.color

	return p
end

--- Ends the write that unmark started: marks the active entries it didn't present.
-- Such as a ninth debuff, which gets no slot.
-- tab: st target's state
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

-- For callers that tick a timer per state. "staggered" starts the overhead states at different phases, so they poll in
-- different frames, and a due tick keeps the timer's overshoot: reset to 0, the timers would fall back into step.
-- "legacy" starts them at 0 and resets a timer to 0, for comparisons during development.
-- In a block with its constants as literals, as the main chunk has 199 of LuaJIT's 200 locals here.
do
	local schedule = "staggered"
	local phases_given = 0

	--- Chooses the poll schedule, for development. It is never saved.
	-- string: name "staggered" or "legacy"
	-- treturn: bool false for any other name, which is ignored
	function Status.set_schedule(name)
		if name ~= "staggered" and name ~= "legacy" then
			return false
		end

		schedule = name

		return true
	end

	--- Returns the poll schedule in use.
	-- treturn: string
	function Status.get_schedule()
		return schedule
	end

	--- Returns where a new overhead state's timer starts. Boss states start at POLL_INTERVAL, so they poll at once.
	-- treturn: number seconds
	function Status.next_phase()
		if schedule == "legacy" then
			return 0
		end

		local k = phases_given

		phases_given = k + 1

		-- The golden ratio's fractional part.
		return k * 0.6180339887498949 % 1 * POLL_INTERVAL
	end

	--- Returns the timer after a due tick. A long frame's overshoot is taken modulo the interval, for one poll a frame.
	-- number: timer at least POLL_INTERVAL
	-- treturn: number seconds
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

--- Fills a table with the ids of the entries that read each buff template, whether its source counts or not.
-- Allocates, so only for tests and the buff audit.
-- ?tab: out table to fill
-- treturn: tab arrays of ids by template name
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

	--- Fills an array with what each source took from BuffTemplates. Allocates, so only for tests and tools.
	-- A record has id, name, rule and off (false, or why it doesn't count). One that counts also has cap, duration,
	-- TIMER.values' fields, and what its rule uses: per, op, base, value or tiers.
	-- ?tab: out array to fill
	-- treturn: tab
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
