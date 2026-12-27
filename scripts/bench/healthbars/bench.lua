-- Synthetic cost benchmark for Healthbars.
-- Runs the mod's real files inside the game's real HUD code (HudElementBase, HudElementWorldMarkers,
-- UIWidget, UIPasses, UIRenderer, UIScenegraph, HuskHealthExtension, read from a copy of the game's
-- Lua source), with engine natives as Lua stand-ins (natives.lua), a fake DMF and a seeded fight.
-- Usage: luajit -joff bench.lua <game source> <Healthbars folder> [scenario] [config] [frames] [mode] [options]
--   game source: the folder that holds the game's `scripts` folder
--   Healthbars folder: the mod folder to measure, or `none` for the cost of the empty HUD
--   scenario: light | heavy (default) | extreme
--   config: bars (default) | debuffs | full | full_alt | text | text_alt | status | status_alt, or a render config:
--     hudscale | alpha | intensity | snap | renderpass | layer7 (the bars config with one HUD render
--     setting changed); see README.md
--   mode: time (default) | count
--   options, as key=value, anywhere after the Healthbars folder:
--     renderer=markers | r: the world-marker template, or Path R's HUD element; without it the
--       renderer the tree draws with by default (see README.md)
--     los=default | assume_clear: new bars start in clear view (see README.md)
--     peer=default | client: client takes away what only a host knows (see README.md)
--     schedule=staggered (default) | legacy: the DoT and debuff indicators' poll schedule, through the
--       mod's session flag (see README.md); a tree without the flag ignores it
--     boss=N (default 0): N Plague Ogryns with boss health bars, drawn by the game's own
--       HudElementBossHealth (see README.md)
--     occupant=compass (with boss=N): a stand-in for the Expedition compass in the HUD's element
--       maps, shown and hidden every 3 s (see README.md)
--     marks=M (with boss=N; 0 to 3, default 0): every boss carries M grudge marks (see README.md)
--     reports=default | full: full gives every attack report the hit's weakspot and critical hit, and
--       on a client leaves only a killing blow's report without its unit (see README.md)
--     warning=default | off: off turns Warn before effects end off, for comparisons with trees before it
--       (see README.md)
--     order=default | spawn: spawn has overlapping bars lie on each other in the order in which the enemies
--       appeared, for comparisons with trees before the nearest lay on top (see README.md)
--     cover=default | on: on turns Fade healthbars behind other enemies on, with stand-ins for what it
--       reads of the game (see README.md)
--     numbers=default | off: off turns the numbers of the boss bars off, for comparisons with trees before
--       them (see README.md)
-- The fight is the same in every config: enemies carry debuffs whether or not the mod shows them.
-- The status configs add tags, debuffs on enemies never hit (see tag_step).
local SOURCE_ROOT, MOD_ROOT = arg[1], arg[2]
local POSITIONAL, OPTIONS = {}, {}

for i = 3, #arg do
	local key, value = arg[i]:match("^([%w_]+)=(.*)$")

	if key then
		OPTIONS[key] = value
	else
		POSITIONAL[#POSITIONAL + 1] = arg[i]
	end
end

local SCENARIO, CONFIG = POSITIONAL[1] or "heavy", POSITIONAL[2] or "bars"
local FRAMES = tonumber(POSITIONAL[3] or "3600")
local MODE = POSITIONAL[4] or "time"
-- Nil until the mod has loaded when no renderer is given (see "Load the mod").
local RENDERER = OPTIONS.renderer
local LOS = OPTIONS.los or "default"
local PEER = OPTIONS.peer or "default"
local SCHEDULE = OPTIONS.schedule or "staggered"
local BOSS = tonumber(OPTIONS.boss or "0")
local OCCUPANT = OPTIONS.occupant
local MARKS = tonumber(OPTIONS.marks or "0")
local REPORTS = OPTIONS.reports or "default"
local WARNING = OPTIONS.warning or "default"
local ORDER = OPTIONS.order or "default"
local BENCH_DIR = arg[0]:match("^(.*)[/\\]") or "."

if not SOURCE_ROOT or not MOD_ROOT then
	io.stderr:write("usage: luajit -joff bench.lua <game source> <Healthbars folder | none> [scenario] [config] [frames] [mode] [renderer=markers|r] [los=default|assume_clear] [peer=default|client] [schedule=staggered|legacy] [boss=N] [occupant=compass] [marks=N] [reports=default|full] [warning=default|off] [order=default|spawn] [cover=default|on] [numbers=default|off]\n")
	os.exit(1)
end

local KNOWN_SCENARIOS = { light = true, heavy = true, extreme = true }
-- The render configs: the bars config, drawn with one HUD render setting changed.
local RENDER_CONFIGS = { hudscale = true, alpha = true, intensity = true, snap = true, renderpass = true, layer7 = true }
local KNOWN_CONFIGS = { bars = true, debuffs = true, full = true, full_alt = true, text = true, text_alt = true,
	status = true, status_alt = true }

for name in pairs(RENDER_CONFIGS) do
	KNOWN_CONFIGS[name] = true
end

local KNOWN_OPTIONS = { renderer = true, los = true, peer = true, schedule = true, boss = true, occupant = true, marks = true,
	reports = true, warning = true, order = true, cover = true, numbers = true }
local bad_option

for key in pairs(OPTIONS) do
	if not KNOWN_OPTIONS[key] then
		bad_option = key
	end
end

if not KNOWN_SCENARIOS[SCENARIO] or not KNOWN_CONFIGS[CONFIG] or not FRAMES or (MODE ~= "time" and MODE ~= "count")
	or bad_option or (RENDERER ~= nil and RENDERER ~= "markers" and RENDERER ~= "r")
	or (LOS ~= "default" and LOS ~= "assume_clear")
	or (PEER ~= "default" and PEER ~= "client") or (SCHEDULE ~= "staggered" and SCHEDULE ~= "legacy")
	or not BOSS or BOSS < 0 or BOSS > 12 or BOSS % 1 ~= 0
	or (OCCUPANT ~= nil and OCCUPANT ~= "compass") or not MARKS or MARKS < 0 or MARKS > 3 or MARKS % 1 ~= 0
	or ((OCCUPANT ~= nil or MARKS > 0) and BOSS == 0) or (REPORTS ~= "default" and REPORTS ~= "full")
	or (WARNING ~= "default" and WARNING ~= "off") or (ORDER ~= "default" and ORDER ~= "spawn")
	or (OPTIONS.cover ~= nil and OPTIONS.cover ~= "default" and OPTIONS.cover ~= "on")
	or (OPTIONS.numbers ~= nil and OPTIONS.numbers ~= "default" and OPTIONS.numbers ~= "off") then
	io.stderr:write("scenario: light | heavy | extreme; config: bars | debuffs | full | full_alt | text | text_alt | status | status_alt | hudscale | alpha | intensity | snap | renderpass | layer7; frames: a number; mode: time | count; options: renderer=markers|r, los=default|assume_clear, peer=default|client, schedule=staggered|legacy, boss=0..12, occupant=compass and marks=0..3 (both with boss=1 or more), reports=default|full, warning=default|off, order=default|spawn, cover=default|on, numbers=default|off\n")
	os.exit(1)
end

local SOURCE = SOURCE_ROOT:gsub("[/\\]+$", "") .. "/"
local WITH_MOD = MOD_ROOT ~= "none"
-- The status configs: full's and full_alt's settings without walls, and tags (see tag_step).
local STATUS_CONFIG = CONFIG == "status" or CONFIG == "status_alt"
-- The configs with every display on, the text configs and the status configs also get critical and
-- weakspot hits, so that those paths run too.
local FULL = CONFIG == "full" or CONFIG == "full_alt" or CONFIG == "text" or CONFIG == "text_alt" or STATUS_CONFIG
-- The configs with every display on also get walls that block the line of sight of a changing
-- third of the bars. The text and status configs get none: the two renderers' walls differ (see
-- world_step), so without them every bar and text of the world markers can pair with one of Path R's.
local WALLS = CONFIG == "full" or CONFIG == "full_alt"
-- The text configs also let those hits reach the damage numbers and labels on the host's path: their
-- breeds get a weak spot and an armour override on the head (see the breed table), and a unit's
-- critical flag is cleared at the start of the fight's step, not at its end (see world_step).
local TEXT_CONFIG = CONFIG == "text" or CONFIG == "text_alt"
-- A client: hits leave no last damaging unit on the husk, which only the host sets
-- (husk_health_extension.lua:105-118), and some attack reports name no unit (see hit()). Without
-- it, the bench's session still says client (is_server false), but a hit records what a host knows,
-- as the recordings of the world markers have always had it.
local CLIENT = PEER == "client"
-- reports=full: every attack report carries the hit's weakspot (a head hit) and critical hit, and a
-- report leaves out its unit only where the game's does, for a client's killing blow (see hit()).
-- Path R's ring (HealthbarsRecords.lua's on_report), and on trees up to 998ccc2 the world markers'
-- attack-report hook, then have the colours a client's damage numbers take from the reports.
-- Without it the reports carry neither, as they always have.
local REPORTS_FULL = REPORTS == "full"
local DT = 1 / 60

-- The render configs' settings.
local HUD_SCALE = CONFIG == "hudscale" and 1.3333 or 1
local DRAW_LAYER = CONFIG == "layer7" and 7 or 0
local RENDER_PASS = CONFIG == "renderpass"

package.path = SOURCE .. "?.lua;" .. BENCH_DIR .. "/?.lua;" .. package.path

-- A microsecond clock: the performance counter on Windows, os.clock elsewhere.
local ffi = require("ffi")
local TICK_US, now_ticks

if ffi.os == "Windows" then
	ffi.cdef([[
	int QueryPerformanceCounter(int64_t *c);
	int QueryPerformanceFrequency(int64_t *f);
	]])

	local qpc = ffi.new("int64_t[1]")
	local qpf = ffi.new("int64_t[1]")

	ffi.C.QueryPerformanceFrequency(qpf)

	TICK_US = 1e6 / tonumber(qpf[0])
	now_ticks = function()
		ffi.C.QueryPerformanceCounter(qpc)

		return qpc[0]
	end
else
	TICK_US = 1e6
	now_ticks = os.clock
end

local N = require("natives")

-- What record.lua writes in the header of a file for compare.lua. The renderer is the one that
-- draws, set once the mod has loaded (see "Load the mod").
N.bench_info = { renderer = RENDERER, config = CONFIG, draw_layer = DRAW_LAYER }

if RENDER_PASS then
	-- A render pass flag the material flags can show (natives.lua answers 0 for every flag); the
	-- game's renderer reads it at each call (ui_renderer.lua:37-39).
	rawset(GuiMaterialFlag, "GUI_RENDER_PASS_LAYER", 64)
end

-- Bars on screen, for the count mode: one end cap with an alpha above 0 per bar, whichever
-- renderer draws it. Wrapped before the game's renderer keeps the function (ui_renderer.lua:196-198),
-- and only in the count mode, so the timing runs pay nothing for it.
local CAP_MATERIAL = "content/ui/materials/bars/simple/end"
local caps_shown = 0

if MODE == "count" then
	local bitmap = Gui2.bitmap

	rawset(Gui2, "bitmap", function(gui, material, flags, position, size, options)
		if N.counting and material == CAP_MATERIAL and options and options.color and options.color[1] > 0 then
			caps_shown = caps_shown + 1
		end

		return bitmap(gui, material, flags, position, size, options)
	end)
end

-- Seeded generator --------------------------------------------------------------------------------
local rng = 12345

local function rand()
	rng = rng * 16807 % 2147483647

	return rng / 2147483647
end

local function rand_range(a, b)
	return a + (b - a) * rand()
end

-- Globals the game defines ------------------------------------------------------------------------
GameParameters = {}
BUILD = "release"
PLATFORM = "win32"
DEDICATED_SERVER = false
IS_WINDOWS = true
ALIVE = {}
HEALTH_ALIVE = {}
BLACKBOARDS = setmetatable({}, { __mode = "k" })
POSITION_LOOKUP = {}
Managers = {}

function fassert(c, ...) if not c then error(string.format(...), 2) end end
function ferror(...) error(string.format(...), 2) end
function Log() end
Log = setmetatable({}, { __index = function() return function() end end })

local function read_file(path)
	local f = assert(io.open(path, "rb"))
	local s = f:read("*a")

	f:close()

	return s
end

EngineOptimized = setmetatable({}, { __index = function() return function() end end })
require("table.clear")
require("scripts/foundation/utilities/class")
-- The game's class registry as DMF and mods read it (CLASS.Name); unknown classes get a placeholder.
-- A loaded class is in it with rawget too, as with the mod loader.
CLASS = setmetatable({}, { __index = function(_, k) return CLASSES[k] or class(k) end })

do
	local game_class = class

	class = function(name, ...)
		local result = game_class(name, ...)

		rawset(CLASS, name, result)

		return result
	end
end

require("scripts/foundation/utilities/settings")
require("scripts/foundation/utilities/callback")
require("scripts/foundation/utilities/table")
require("scripts/foundation/utilities/math")
require("scripts/foundation/utilities/string")
require("scripts/foundation/utilities/color")

local GS_FIELD = N.native("GameSession.game_object_field", function(_, id, field)
	local u = N.units_by_go[id]

	return u and u.go[field] or 0
end)

GameSession = { game_object_field = GS_FIELD }

-- Breeds parsed from the game's breed files (name, tags, a few fields) ----------------------------
local breeds = {}
local breed_list = {}

do
	local list = read_file(SOURCE .. "scripts/settings/breed/breeds.lua")

	for path in list:gmatch('_create_breed_entry%("([^"]+)"%)') do
		local text = read_file(SOURCE .. path .. ".lua")
		local block = text:match("\n%s*tags = (%b{})")
		local tags = {}

		if block then
			for tag in block:gmatch("%[breed_tags%.([%w_]+)%]%s*=%s*true") do
				tags[tag] = true
			end

			for tag in block:gmatch("\n%s*([%w_]+)%s*=%s*true") do
				tags[tag] = true
			end
		end

		local name = text:match('\nlocal breed_name = "([%w_]+)"') or path:match("([%w_]+)_breed$")
		local breed = {
			name = name,
			tags = tags,
			breed_type = "minion",
			ranged = text:find("\n%s*ranged = true") ~= nil,
			base_height = tonumber(text:match("\n%s*base_height = ([%d%.]+)")) or 1.8,
			display_name = "loc_breed_display_name_" .. name,
			armor_type = "armored",
			hit_zones = {},
		}

		-- The text configs: a weak spot and super armour on the head, as the game's breeds give them
		-- (renegade_berzerker_breed.lua:450-452, chaos_ogryn_houndmaster_breed.lua:441-442), so that
		-- a head hit colours its damage number and changes the armour label. Added after the
		-- constructor, so the other configs' breeds keep the shape they always had.
		if TEXT_CONFIG then
			breed.hit_zone_weakspot_types = { head = "headshot" }
			breed.hitzone_armor_override = { head = "super_armor" }
		end

		breeds[name] = breed
		breed_list[#breed_list + 1] = breed
	end
end

local function is_elite_or_special(b)
	return b.tags.elite or b.tags.special
end

local elite_pool, horde_pool = {}, {}

for _, b in ipairs(breed_list) do
	local name = b.name

	if b.tags.minion and not name:find("mutator") and not b.tags.monster and not b.tags.captain and not b.tags.cultist_captain then
		if is_elite_or_special(b) then
			elite_pool[#elite_pool + 1] = b
		elseif b.tags.horde or b.tags.roamer then
			horde_pool[#horde_pool + 1] = b
		end
	end
end

table.sort(elite_pool, function(a, b) return a.name < b.name end)
table.sort(horde_pool, function(a, b) return a.name < b.name end)

-- Game modules the mod requires: real where it runs offline, otherwise data-only stand-ins ----------
package.preload["scripts/settings/breed/breeds"] = function() return breeds end
package.preload["scripts/settings/breed/breed_actions"] = function() return {} end
package.preload["scripts/extension_systems/behavior/nodes/actions/bt_stagger_action"] = function()
	local c = class("BtStaggerAction")
	c.enter = function() end
	c.leave = function() end
	return c
end
package.preload["scripts/extension_systems/health/health_extension"] = function()
	local c = class("HealthExtension", "HealthExtensionBase")
	c.init = function() end
	return c
end
package.preload["scripts/managers/ui/ui_sequence_animator"] = function()
	local c = class("UISequenceAnimator")
	return c
end
package.preload["scripts/managers/input/input_device"] = function() return { gamepad_active = false } end
package.preload["scripts/managers/ui/ui_passes_testify"] = function() return nil end

-- The world -------------------------------------------------------------------------------------------
N.units_by_go = {}

local units = {}
-- The health system's extensions by unit, as ExtensionSystemBase keeps them (_unit_to_extension_map):
-- Path R scans it when its element is created, and the resync walks it.
local health_extensions = {}
local next_go = 0
local camera = { pos = { 0, 0, 1.7 }, rot = N.quat(math.pi * 0.5, 0) }
local player_unit = { x = 0, y = 0, z = 0, nodes = { j_head = 7 }, node_heights = { [1] = 0, [7] = 1.7 }, player = true, extensions = {} }

player_unit.extensions.unit_data_system = {
	breed = function() return { name = "human", tags = {} } end,
	read_component = function() return { alternate_fire = false, is_active = false } end,
}

ALIVE[player_unit] = true
HEALTH_ALIVE[player_unit] = true

local HuskHealthExtension

-- Buffs: a minion's buff extension (buff_extension_base.lua: _buffs, _stacking_buffs, _keywords,
-- _stat_buffs and their getters, and _is_server, :41-44: a host's, a client's with peer=client) and
-- buff instances with the methods of buffs/buff.lua. The templates carry the fields of the game's
-- (settings/buff/weapon_buff_templates.lua). A buff has the game's raw fields too, as code that reads
-- them takes them (buff.lua:105-118): _template, _template_name, _start_time, and the stack count in
-- _template_context.stack_count. Its duration() is the duration it was last added with, which its
-- progress counts down; its _start mirrors _start_time.
local BUFF_TEMPLATES = {
	bleed = { max_stacks = 16, keywords = { "bleeding" } },
	flamer_assault = { max_stacks = 31, keywords = { "burning" } },
	warp_fire = { max_stacks = 31, keywords = { "burning", "warpfire_burning" } },
	neurotoxin_interval_buff = { max_stacks = 30, keywords = { "toxin" } },
	shock_grenade_interval = { max_stacks = 1, keywords = { "electrocuted", "shock_grenade_shock" } },
	rending_debuff = { max_stacks = 16, duration = 5, stat_buffs = { rending_multiplier = 0.025 } },
}

for name, template in pairs(BUFF_TEMPLATES) do
	template.name = name
end

-- These templates stand in for the game's BuffTemplates, from which the mod's status engine reads its
-- sources' values, stack caps and durations at load: rending_debuff's value and duration as the
-- game's (weapon_buff_templates.lua:384-394; the full_alt config shows Brittleness in Time (s)), the
-- DoTs' stack caps. The sources the fight never applies are off, which changes no drawing.
package.preload["scripts/settings/buff/buff_templates"] = function() return BUFF_TEMPLATES end

-- The game's DamageProfileTemplates, for the reports of the fight's hits and what a client's Time (s)
-- looks up of them (HealthbarsRenewals.lua): the fight's shot, a rifle's, which renews nothing, and
-- the profiles of the mod's rules that no hit here has, with their flags (test_audit.lua holds them against the
-- tests' own stand-ins).
local DAMAGE_PROFILES = {}

for name in ([[default_lasgun_killshot default_meltagun_secondary
	phosphor_pistol_m1_m1_dmg phosphor_pistol_backblast_explosion
	default_flamer_assault default_flamer_assault_burst default_flamer_pistol_assault
	default_flamer_pistol_assault_double default_flamer_pistol_assault_burst
	default_flamer_pistol_assault_burst_double companion_servo_skull_flamer
	default_companion_servo_skull_lasgun_killshot improved_companion_servo_skull_lasgun_killshot
	shotgun_assault_burninating maul_2h_light_tank maul_2h_light_pushfollow maul_2h_heavy_tank
	maul_2h_light_smiter maul_2h_heavy_smiter maul_2h_p1_m1_special_shout default_warpfire_assault
	default_warpfire_assault_burst chordclaw_stab_bleed force_staff_ball saw_light_linesman_ap
	saw_light_smiter_ap saw_heavy_linesman_ap saw_heavy_sticky_ap saw_heavy_sticky_ap_rip
	light_combatsword_p2_special shotgun_p4_m2 powermaul_explosion powermaul_explosion_outer powermaul_explosion_m2
	powermaul_explosion_outer_m2 ogryn_powermaul_explosion ogryn_powermaul_explosion_outer
	powermaul_shield_block_special powermaul_p3_pushfollow_special
	powermaul_p3_arc_chain_lightning_link_damage close_gauntlet_demolitions close_special_gauntlet_demolitions
	default_gauntlet_demolitions ogryn_thumper_p1_m2_close ogryn_thumper_p1_m2_close_instant
	ogryn_thumper_p1_m2_default ogryn_thumper_p1_m2_default_instant close_force_staff_demolition
	default_force_staff_demolition close_force_staff_p4_demolition force_staff_p4_demolition
	arc_grenade_chain_jump_damage dauntless_buff_drone adamant_companion_initial_pounce bleeding
	powermaul_p3_light_linesman powermaul_p3_light_tank powermaul_p3_light_smiter
	powermaul_p3_light_smiter_pushfollow powermaul_p3_heavy_tank powermaul_p3_heavy_smiter powermaul_weapon_special
	arc_grenade cryptic_discharge_explosion force_field_explosion_damage cryptic_overload_keystone_debuff_explosion
	zealot_dash_impact ogryn_charge_impact ogryn_charge_impact_damage adamant_charge_impact slide_knockdown
	ogryn_dodge_impact push_test psyker_shield_stagger dauntless_whip dauntless_whip_flay
	hordes_buff_damage_reflection_hit hordes_buff_high_damage_reflection_hit zealot_throwing_knives
	psyker_throwing_knives psyker_throwing_knives_pierce psyker_throwing_knives_aimed
	psyker_throwing_knives_aimed_pierce psyker_throwing_knives_psychic_fortress frag_grenade_impact
	krak_grenade_impact fire_grenade_impact adamant_grenade_impact ogryn_grenade_impact ogryn_grenade_box_impact
	ogryn_grenade_box_cluster_impact ogryn_friendly_rock_impact broker_flash_grenade_impact
	broker_missile_launcher_impact]]):gmatch("%S+") do
	DAMAGE_PROFILES[name] = { name = name }
end

DAMAGE_PROFILES.force_staff_ball.force_staff_primary = true
DAMAGE_PROFILES.default_warpfire_assault_burst.force_staff_primary = true
DAMAGE_PROFILES.saw_heavy_sticky_ap_rip.skip_on_hit_proc = true
DAMAGE_PROFILES.powermaul_weapon_special.skip_on_hit_proc = true
DAMAGE_PROFILES.adamant_companion_initial_pounce.initial_pounce = true

for name in ([[light_combatsword_p2_special maul_2h_p1_m1_special_shout powermaul_p3_pushfollow_special
	powermaul_weapon_special]]):gmatch("%S+") do
	DAMAGE_PROFILES[name].weapon_special = true
end

for name in ([[close_gauntlet_demolitions close_special_gauntlet_demolitions default_gauntlet_demolitions
	ogryn_thumper_p1_m2_close ogryn_thumper_p1_m2_close_instant ogryn_thumper_p1_m2_default
	ogryn_thumper_p1_m2_default_instant]]):gmatch("%S+") do
	DAMAGE_PROFILES[name].count_as_ranged_attack = true
end

package.preload["scripts/settings/damage/damage_profile_templates"] = function() return DAMAGE_PROFILES end

local Buff = {}

Buff.__index = Buff

function Buff.template_name(self) return self._template.name end
function Buff.template(self) return self._template end
function Buff.stack_count(self) return self._template_context.stack_count end
function Buff.max_stacks(self) return self._template.max_stacks end
function Buff.start_time(self) return self._start end
function Buff.duration(self) return self._duration end
function Buff.duration_progress(self)
	local span = self._until - self._start

	return span > 0 and math.max(0, 1 - ((N.now or 0) - self._start) / span) or 0
end

local BuffExtension = {}

BuffExtension.__index = BuffExtension

function BuffExtension.buffs(self) return self._buffs end
function BuffExtension.keywords(self) return self._keywords end
function BuffExtension.stat_buffs(self) return self._stat_buffs end
function BuffExtension.has_keyword(self, keyword) return not not self._keywords[keyword] end

function BuffExtension.has_any_keyword(self, keywords)
	for i = 1, #keywords do
		if self._keywords[keywords[i]] then
			return true
		end
	end

	return false
end

-- buff_extension_base.lua:818-831; the boss health element scans its grudge mark templates with it
-- on every bar in every frame (hud_element_boss_health.lua:595-604).
function BuffExtension.has_buff_using_buff_template(self, name)
	local buffs = self._buffs

	for i = 1, #buffs do
		if buffs[i]._template.name == name then
			return true
		end
	end

	return false
end

function BuffExtension.current_stacks(self, name)
	local buff = self._stacking_buffs[name]

	return buff and buff._template_context.stack_count or 0
end

function BuffExtension.buff_duration_progress(self, name)
	local buff = self._stacking_buffs[name]

	return buff and buff:duration_progress() or 0
end

-- As _update_stat_buffs_and_keywords (buff_extension_base.lua:330-353): the same two tables are
-- cleared and filled again.
function BuffExtension._refresh(self)
	local keywords, stat_buffs = self._keywords, self._stat_buffs
	local rending = 0

	table.clear(keywords)
	table.clear(stat_buffs)

	for i = 1, #self._buffs do
		local buff = self._buffs[i]
		local template = buff._template

		for j = 1, template.keywords and #template.keywords or 0 do
			keywords[template.keywords[j]] = true
		end

		if template.stat_buffs then
			rending = rending + template.stat_buffs.rending_multiplier *
				math.min(buff._template_context.stack_count, template.max_stacks)
		end
	end

	if rending > 0 then
		stat_buffs.rending_multiplier = 1 + rending
	end
end

function BuffExtension._add(self, name, stacks, duration)
	local buff = self._stacking_buffs[name]
	local template = BUFF_TEMPLATES[name]
	local now = N.now or 0

	if not buff then
		buff = setmetatable({ _template = template, _template_name = name, _template_context = { stack_count = 0 } },
			Buff)
		self._stacking_buffs[name] = buff
		self._buffs[#self._buffs + 1] = buff
	end

	local context = buff._template_context

	context.stack_count = math.min(context.stack_count + stacks, template.max_stacks)
	buff._start = now
	buff._start_time = now
	buff._duration = duration
	buff._until = now + duration
	self:_refresh()
end

function BuffExtension._expire(self, now)
	local buffs = self._buffs
	local changed = false

	for i = #buffs, 1, -1 do
		if buffs[i]._until <= now then
			self._stacking_buffs[buffs[i]._template.name] = nil
			table.remove(buffs, i)
			changed = true
		end
	end

	if changed then
		self:_refresh()
	end
end

local function buff_extension()
	return setmetatable({ _is_server = not CLIENT, _buffs = {}, _stacking_buffs = {}, _keywords = {},
		_stat_buffs = {} }, BuffExtension)
end

-- What a hit leaves on an enemy, with its own generator so the fight is the same with or without it:
-- chance, stacks added (from, to) and seconds until the debuff is gone unless it is applied again.
local DEBUFF_ON_HIT = {
	{ "bleed", 0.5, 2, 6, 4 },
	{ "rending_debuff", 0.5, 2, 6, 5 },
	{ "flamer_assault", 0.3, 3, 8, 6 },
	{ "warp_fire", 0.15, 2, 5, 8 },
	{ "neurotoxin_interval_buff", 0.15, 3, 8, 5 },
	{ "shock_grenade_interval", 0.15, 1, 1, 8 },
}
local buff_rng = 24680

local function buff_rand()
	buff_rng = buff_rng * 16807 % 2147483647

	return buff_rng / 2147483647
end

local function apply_debuffs(u)
	local ext = u.extensions.buff_system

	for i = 1, #DEBUFF_ON_HIT do
		local d = DEBUFF_ON_HIT[i]

		if buff_rand() < d[2] then
			ext:_add(d[1], d[3] + math.floor(buff_rand() * (d[4] - d[3] + 1)), d[5])
		end
	end
end

local function spawn(breed, x, y)
	next_go = next_go + 1

	local max_health = rand_range(300, 3000)
	local u = {
		x = x,
		y = y,
		home_x = x,
		home_y = y,
		z = 0,
		yaw = rand_range(0, 6.28),
		breed = breed,
		nodes = { j_head = 7, j_spine = 5, j_hips = 3 },
		node_heights = { [1] = 0, [3] = 1.0, [5] = 1.3, [7] = breed.base_height - 0.15 },
		go = { health = max_health, damage = 0, hit_mass = 1 },
		go_id = next_go,
		data = {},
	}

	N.units_by_go[next_go] = u

	local unit_data = {
		breed = function() return breed end,
		breed_name = function() return breed.name end,
		is_companion = function() return false end,
		read_component = function() return {} end,
	}

	u.extensions = {
		unit_data_system = unit_data,
		buff_system = buff_extension(),
		toughness_system = nil,
	}

	ALIVE[u] = true
	HEALTH_ALIVE[u] = true
	POSITION_LOOKUP[u] = N.vec(x, y, 0)
	BLACKBOARDS[u] = { perception = {}, behavior = {} }
	units[#units + 1] = u

	-- The game creates the health extension on spawn, after setting HEALTH_ALIVE
	-- (health_system.lua:47-51); the mod hooks its init.
	local ext = HuskHealthExtension:new({}, u, { has_health_bar = false }, "session", next_go, 1)

	u.extensions.health_system = ext
	health_extensions[u] = ext

	return u
end

ScriptUnit = {
	has_extension = function(unit, system)
		local e = unit.extensions

		return e and e[system]
	end,
	extension = function(unit, system)
		local e = unit.extensions

		return assert(e and e[system], system)
	end,
}

-- Managers ------------------------------------------------------------------------------------------
local receivers = {}

Managers.event = {
	register = function(_, obj, event, method)
		receivers[event] = receivers[event] or {}
		receivers[event][#receivers[event] + 1] = { obj, method }
	end,
	unregister = function(_, obj, event)
		local list = receivers[event]

		if list then
			for i = #list, 1, -1 do
				if list[i][1] == obj then
					table.remove(list, i)
				end
			end
		end
	end,
	trigger = function(_, event, ...)
		local list = receivers[event]

		if list then
			for i = 1, #list do
				local r = list[i]

				r[1][r[2]](r[1], ...)
			end
		end
	end,
}

local raycasts = {}
local raycast_count = 0
local NO_HAVOC_GAME_MODE = { extension = function() return nil end }

Managers.state = {
	game_mode = {
		game_mode_name = function() return "coop_complete_objective" end,
		-- No Havoc: the boss health element asks for its extension at an encounter's start
		-- (hud_element_boss_health.lua:516).
		game_mode = function() return NO_HAVOC_GAME_MODE end,
		create_safe_raycast_object = function() return {} end,
		add_safe_raycast = function(_, obj, from, dir, len, cb, ...)
			if N.counting then
				N.counts["raycast"] = (N.counts["raycast"] or 0) + 1
			end

			raycast_count = raycast_count + 1
			raycasts[#raycasts + 1] = { cb, { ... } }
		end,
		settings = function() return {} end,
	},
	difficulty = {
		get_minion_max_health = function(_, name) return 1000 end,
		get_table_entry_by_challenge = function() return 1 end,
		get_difficulty = function() return 3 end,
		get_challenge = function() return 3 end,
	},
	mission = { mission = function() return { game_mode_name = "coop_complete_objective", name = "bench" } end, mission_name = function() return "bench" end },
	game_session = { game_session = function() return "session" end, is_server = function() return false end },
	unit_spawner = { game_object_id = function(_, u) return u.go_id end, unit = function() return nil end },
	player_unit_spawn = {
		owner = function(_, unit)
			if unit == player_unit then
				return Managers.player._local
			end
		end,
	},
	extension = {
		system = function(_, name) return Managers._systems[name] end,
		has_system = function(_, name) return Managers._systems[name] ~= nil end,
		system_by_extension = function() return nil end,
	},
	camera = {},
}

Managers._systems = {
	health_system = { _unit_to_extension_map = health_extensions },
}

local local_player = {
	player_unit = player_unit,
	remote = false,
	is_human_controlled = function() return true end,
	local_player_id = function() return 1 end,
	peer_id = function() return "me" end,
	unique_id = function() return "me" end,
	name = function() return "Bench" end,
	archetype_name = function() return "veteran" end,
	viewport_name = "player1",
}

Managers.player = {
	_local = local_player,
	local_player = function() return local_player end,
	local_player_safe = function() return local_player end,
	players = function() return { me = local_player } end,
	player_by_unit = function(_, u) return u == player_unit and local_player or nil end,
}
Managers.world = { has_world = function() return true end, world = function() return {} end }
World.physics_world = function() return { physics_world = true } end
World.get_data = function(_, key) if key == "physics_world" then return { physics_world = true } end end
Managers.localization = { localize = function(_, key) return key end, language = function() return "en" end }
Managers.time = { time = function() return N.now or 0 end, has_timer = function() return true end }
Managers.ui = { get_hud = function() return Managers._hud end, play_2d_sound = function() end }
Managers.input = {}
Managers.font = { data_by_type = function(_, font_type) return { path = "content/ui/fonts/" .. tostring(font_type), render_flags = 0 } end }
Managers.package = { has_loaded = function() return true end, load = function() end, release = function() end }

-- Real game classes --------------------------------------------------------------------------------
require("scripts/extension_systems/health/health_extension_base")
HuskHealthExtension = require("scripts/extension_systems/health/husk_health_extension")

local AttackReportManager = class("AttackReportManager")

AttackReportManager.add_attack_result = function() end

local attack_report_manager = AttackReportManager:new()

-- The manager's ring of attack reports, as AttackReportManager.init builds it
-- (attack_report_manager.lua:23, 38-60). Path R reads the reports from it. hit() writes each
-- report into it the way add_attack_result does (attack_report_manager.lua:101-145); the bench does
-- that before it calls add_attack_result, whose own body is empty here, so the mod's
-- attack-report hooks run after the write, as in the game, and the timed hook calls hold no game
-- work.
local RING_SIZE = 2048
local ring_buffer = {}

for i = 1, RING_SIZE do
	ring_buffer[i] = {
		attacked_unit = nil,
		attacking_unit = nil,
		hit_weakspot = false,
		damage = 0,
		absorbed_damage = 0,
		attack_result = "died",
		attack_type = "melee",
		damage_efficiency = "full",
	}
end

attack_report_manager._ring_buffer = ring_buffer
attack_report_manager._write_index = 1
Managers.state.attack_report = attack_report_manager

local function write_attack_report(damage_profile, attacked_unit, attacking_unit, hit_weakspot, damage, attack_result,
	attack_type, damage_efficiency, is_critical_strike)
	local index = attack_report_manager._write_index
	local entry = ring_buffer[index]

	entry.damage_profile = damage_profile
	entry.attacked_unit = attacked_unit
	entry.attacking_unit = attacking_unit
	entry.hit_weakspot = hit_weakspot
	entry.damage = damage
	entry.attack_result = attack_result
	entry.attack_type = attack_type
	entry.damage_efficiency = damage_efficiency
	entry.is_critical_strike = is_critical_strike
	attack_report_manager._write_index = index % RING_SIZE + 1
end

local UIWidget = require("scripts/managers/ui/ui_widget")
local UIRenderer = require("scripts/managers/ui/ui_renderer")
require("scripts/ui/hud/elements/hud_element_base")
local WorldMarkersSettings = require("scripts/ui/hud/elements/world_markers/hud_element_world_markers_settings")

-- The benchmark measures health bars only, so no vanilla marker templates are loaded.
WorldMarkersSettings.marker_templates = {}

local HudElementWorldMarkers = require("scripts/ui/hud/elements/world_markers/hud_element_world_markers")

require("scripts/ui/hud/elements/hud_health_bar_logic")

-- The boss health element (boss=N), required before the mod loads, so that the fake DMF hooks the
-- game's class and the mod's hook_require finds its definitions loaded. The grudge mark templates
-- stand in for the game's 35 (grudge_marks_templates.lua builds them from
-- base_grudge_marks_templates.lua and live_event_saints_grudge_grudge_marks_templates.lua, whose
-- settings pull in the whole breed tree): 35 names no buff has, so the element's scan per bar per
-- frame (hud_element_boss_health.lua:595-604) costs what it costs in a mission without grudge marks.
local HudElementBossHealth

if BOSS > 0 then
	package.preload["scripts/settings/boss/grudge_marks/grudge_marks_templates"] = function()
		local templates = {}

		for i = 1, 35 do
			templates[i] = { name = "bench_grudge_mark_" .. i, buff_name = "bench_grudge_mark_" .. i,
				loc_string = "loc_bench_grudge_mark_" .. i }
		end

		return templates
	end
	HudElementBossHealth = require("scripts/ui/hud/elements/boss_health/hud_element_boss_health")
end

-- Fake DMF ------------------------------------------------------------------------------------------
local mods = {}
local mod_settings = {}
local unknown_calls = {}

local function resolve(obj)
	if type(obj) == "string" then
		local found = CLASSES[obj] or rawget(_G, obj)

		if not found then
			-- A class the benchmark does not run (boss bar, views): a placeholder keeps the hook harmless.
			io.stderr:write("[dmf] placeholder hook target " .. obj .. "\n")
			found = class(obj)
		end

		return found
	end

	return obj
end

local function mod_path(path)
	local rest = path:match("^[^/]+/(.*)$")

	return MOD_ROOT .. "/" .. rest .. (rest:match("%.lua$") and "" or ".lua")
end

local mod_mt = {}

mod_mt.__index = mod_mt

function mod_mt.get(self, id)
	return mod_settings[id]
end

function mod_mt.set(self, id, value)
	mod_settings[id] = value
end

function mod_mt.is_enabled() return true end
function mod_mt.get_name(self) return self._name end
function mod_mt.localize(self, id) return id end
function mod_mt.echo() end
function mod_mt.info() end
function mod_mt.warning() end
function mod_mt.notify() end
function mod_mt.debug() end
function mod_mt.error(self, ...) io.stderr:write("[mod error] " .. string.format(...) .. "\n") end

function mod_mt.io_dofile(self, path)
	return dofile(mod_path(path))
end

mod_mt.dofile = mod_mt.io_dofile

function mod_mt.hook_safe(self, obj, method, handler)
	local target = resolve(obj)
	local orig = target[method] or function() end

	target[method] = function(...)
		local a, b, c, d = orig(...)

		handler(...)

		return a, b, c, d
	end
end

function mod_mt.hook(self, obj, method, handler)
	local target = resolve(obj)
	local orig = target[method] or function() end

	target[method] = function(...)
		return handler(orig, ...)
	end
end

function mod_mt.hook_origin(self, obj, method, handler)
	resolve(obj)[method] = handler
end

function mod_mt.hook_require(self, path, cb)
	local loaded = package.loaded[path]

	if loaded ~= nil then
		cb(loaded)
	end
end

function mod_mt.add_require_path() end
function mod_mt.command() end
function mod_mt.register_view() end
-- HUD elements, as DMF registers them (custom_hud_elements.lua:170-212): the settings are copied,
-- and the element is injected into the HUD at once if there is one, else into the next HUD, after
-- the game's own elements (custom_hud_elements.lua:218-232). Path R's element registers this way;
-- its validation keeps it out of the HUD unless the renderer is "r".
local hud_element_settings = {}
local inject_hud_element

function mod_mt.register_hud_element(self, element_settings)
	local settings = table.clone(element_settings)

	hud_element_settings[#hud_element_settings + 1] = settings

	if Managers._hud then
		inject_hud_element(settings)
	end

	return true
end

function mod_mt.persistent_table(self, name, default)
	self._persistent = self._persistent or {}
	self._persistent[name] = self._persistent[name] or default or {}

	return self._persistent[name]
end

local function new_mod(name)
	local m = setmetatable({ _name = name }, mod_mt)

	mods[name] = m

	return m
end

get_mod = function(name)
	return mods[name]
end

-- Mod require paths ("<ModName>/scripts/...") resolve to the mod root, as DMF's require does.
table.insert(package.loaders, 2, function(path)
	local first = path:match("^([^/]+)/")

	if first and mods[first] then
		local file = mod_path(path)
		local f = io.open(file, "rb")

		if f then
			f:close()

			return function() return dofile(file) end
		end
	end
end)

local function collect_defaults(widgets, out)
	for _, w in ipairs(widgets or {}) do
		if w.setting_id and w.default_value ~= nil then
			out[w.setting_id] = w.default_value
		end

		collect_defaults(w.sub_widgets, out)
	end
end

-- Settings ----------------------------------------------------------------------------------------
-- Every config starts from the defaults in Healthbars_data.lua.
local PER_ENEMY_DISPLAYS = { "show_damage_numbers", "show_dps", "show_info_label" }
local PER_ENEMY_INDICATORS = { "show_dots", "show_debuffs" }

-- The settings that take the other branches: full_alt's, and text_alt's with the DoTs and debuffs off.
local function apply_alt_settings(s)
	s.post_kill_display_duration = 2
	s.dps_report_duration = 1
	s.dot_numbers_only = true
	s.brittleness_indicator_display = "time"
	s.bleed_display = "icon_only"
	s.show_armour_type_display = "enemy_name"

	for name in pairs(breeds) do
		if s[name .. "_info_label_content"] ~= nil then
			s[name .. "_info_label_content"] = "enemy_name"
		end
	end
end

local function apply_config(s)
	if CONFIG == "bars" or CONFIG == "debuffs" or RENDER_CONFIGS[CONFIG] then
		-- Only the bars, or the bars with the DoT and debuff indicators.
		local indicators = CONFIG == "debuffs"

		for name in pairs(breeds) do
			for _, feature in ipairs(PER_ENEMY_DISPLAYS) do
				if s[name .. "_" .. feature] ~= nil then
					s[name .. "_" .. feature] = false
				end
			end

			for _, feature in ipairs(PER_ENEMY_INDICATORS) do
				if s[name .. "_" .. feature] ~= nil then
					s[name .. "_" .. feature] = indicators
				end
			end
		end

		s.show_damage_numbers = false
		s.show_dps = false
		s.show_armour_type = false
	elseif CONFIG == "full" or CONFIG == "status" then
		-- The defaults: bars, indicators, damage numbers, DPS reports and info labels.
		return
	elseif CONFIG == "full_alt" or CONFIG == "status_alt" then
		apply_alt_settings(s)
	elseif CONFIG == "text" or CONFIG == "text_alt" then
		-- The texts without the DoT and debuff indicators, which Path R draws only from R3 on: the
		-- defaults (text) or full_alt's settings (text_alt), with every breed's dots and debuffs off.
		if CONFIG == "text_alt" then
			apply_alt_settings(s)
		end

		for name in pairs(breeds) do
			for _, feature in ipairs(PER_ENEMY_INDICATORS) do
				if s[name .. "_" .. feature] ~= nil then
					s[name .. "_" .. feature] = false
				end
			end
		end
	else
		error("unknown config " .. CONFIG)
	end
end

-- The HUD -------------------------------------------------------------------------------------------
local hud_parent = {
	player = function() return local_player end,
	player_unit = function() return player_unit end,
	player_camera = function() return camera end,
	is_element_visible = function() return true end,
}

-- Both elements draw with the HUD scale, as the world markers do in a mission
-- (hud_elements_player.lua:275-285): the render configs change these for both.
local ui_renderer = {
	name = "ui_hud_renderer",
	gui = { hud_gui = true },
	gui_retained = { hud_gui = true },
	ui_scenegraph_queue = {},
	base_render_pass = RENDER_PASS and "bench_pass" or nil,
	render_pass_flag = RENDER_PASS or nil,
	scale = 1,
	inverse_scale = 1,
}
local render_settings = {
	scale = HUD_SCALE,
	inverse_scale = 1 / HUD_SCALE,
	alpha_multiplier = CONFIG == "alpha" and 0.6 or 1,
	color_intensity_multiplier = CONFIG == "intensity" and 0.8 or 1,
	snap_pixel_positions = CONFIG == "snap",
	hdr = RENDER_PASS or nil,
}
local input_service = setmetatable({}, { __index = function() return function() return false end end })
local elements = {}
local world_markers
-- The boss health element (boss=N) and its update (with begin_update and end_update) and draw time
-- in the frame, in ticks.
local boss_element
local boss_update_ticks, boss_draw_ticks = 0, 0
-- A player HUD's parameters have no renderer name (ui_manager.lua:464-477).
local hud_params = {}

-- An injected element, as UIHud._add_element creates it (ui_hud.lua:249-268): its validation, then
-- its file, then class:new with the draw layer and the scale. DMF's require runs a registered
-- element's file again for every HUD (DMF require.lua:66-70), so the file is loaded with dofile
-- each time.
inject_hud_element = function(settings)
	local validation_function = settings.validation_function

	if validation_function and not validation_function(hud_params) then
		return
	end

	local class = dofile(mod_path(settings.filename))
	local scale = settings.use_hud_scale and HUD_SCALE or RESOLUTION_LOOKUP.scale

	elements[#elements + 1] = class:new(hud_parent, DRAW_LAYER, scale)
end

local function create_hud()
	world_markers = HudElementWorldMarkers:new(hud_parent, DRAW_LAYER, HUD_SCALE)
	world_markers._player_camera = camera
	elements[#elements + 1] = world_markers

	-- The boss health element uses the HUD scale (hud_elements_player.lua:37-48).
	if HudElementBossHealth then
		boss_element = HudElementBossHealth:new(hud_parent, DRAW_LAYER, HUD_SCALE)
		elements[#elements + 1] = boss_element
	end

	Managers._hud = {
		element = function(_, name)
			for _, e in ipairs(elements) do
				if e.__class_name == name then
					return e
				end
			end
		end,
	}

	for i = 1, #hud_element_settings do
		inject_hud_element(hud_element_settings[i])
	end
end

-- As UIHud updates and draws its elements (ui_hud.lua:339-456): begin_update and end_update only
-- where the element has them, the render settings' alpha back after each draw and the start
-- layer after the last.
local function hud_frame(dt, t)
	boss_update_ticks, boss_draw_ticks = 0, 0

	for i = 1, #elements do
		local e = elements[i]
		local boss = e == boss_element
		local b0 = boss and now_ticks()

		if e.begin_update then
			e:begin_update(dt, t, ui_renderer, render_settings, input_service)
		end

		e:update(dt, t, ui_renderer, render_settings, input_service)

		if e.end_update then
			e:end_update(dt, t, ui_renderer, render_settings, input_service)
		end

		if boss then
			boss_update_ticks = boss_update_ticks + (now_ticks() - b0)
		end
	end

	local alpha_multiplier = render_settings.alpha_multiplier
	local start_layer = render_settings.start_layer

	for i = 1, #elements do
		local e = elements[i]

		if e == boss_element then
			-- record.lua's marks around the boss element's draw (see there), outside the timed span.
			local hook = N.boss_draw_hook

			if hook then
				hook(true)
			end

			local b0 = now_ticks()

			e:draw(dt, t, ui_renderer, render_settings, input_service)
			boss_draw_ticks = boss_draw_ticks + (now_ticks() - b0)

			if hook then
				hook(false)
			end
		else
			e:draw(dt, t, ui_renderer, render_settings, input_service)
		end

		render_settings.alpha_multiplier = alpha_multiplier
	end

	render_settings.start_layer = start_layer
end

-- Load the mod --------------------------------------------------------------------------------------
local mod_object
local runtime

if WITH_MOD then
	mod_object = new_mod("Healthbars")

	local data = dofile(mod_path("Healthbars/scripts/mods/Healthbars/Healthbars_data"))

	collect_defaults(data.options and data.options.widgets, mod_settings)
	apply_config(mod_settings)

	-- Trees before the setting ignore it.
	if WARNING == "off" then
		mod_settings.expiry_warning = false
	end

	if OPTIONS.numbers == "off" then
		mod_settings.boss_healthbar_numbering = "off"
	end

	-- cover=on, before the mod reads the camera's functions. The option has no local of its own, as this chunk is
	-- at Lua's limit.
	if OPTIONS.cover == "on" then
		mod_settings.fade_covered_healthbars = true

		local untagged, tagged = {}, { 1 }
		local side = { relation_units = function() return units end }

		-- The side's list (side.lua:281-283) is the fight's, with the bodies of the dead; one enemy in 16 is tagged,
		-- the others have the empty list of an enemy that can be (smart_tag_system.lua:482-487).
		Managers._systems.side_system = { get_side_from_name = function() return side end }
		Managers._systems.smart_tag_system = {
			unit_tag_ids = function(_, u) return u.go_id % 16 == 0 and tagged or untagged end,
		}
		-- The angle of the camera that draws (natives.lua), 90 degrees across.
		Camera.vertical_fov = N.native("Camera.vertical_fov", function() return 2 * math.atan(N.screen_h / N.screen_w) end)
		-- Who hits two of three enemies (hit), so that the player's own hits don't keep most of them in full strength.
		N.teammate = { teammate = true, extensions = {} }
		ALIVE[N.teammate] = true
	end

	-- The renderer is a session flag the mod reads at load (Healthbars.lua, mod._renderer), set when
	-- renderer= names one; a tree without the switch ignores it.
	if RENDERER then
		mod_object:persistent_table("dev").renderer = RENDERER
	end

	-- So is the indicators' poll schedule (Healthbars.lua, status_schedule); older trees ignore it.
	if SCHEDULE == "legacy" then
		mod_object:persistent_table("dev").status_schedule = "legacy"
	end

	dofile(mod_path("Healthbars/scripts/mods/Healthbars/Healthbars"))

	if mod_object.on_all_mods_loaded then
		mod_object.on_all_mods_loaded()
	end

	-- The renderer that draws, now that the mod has loaded: the one the tree's renderer switch chose
	-- (mod._renderer, from the session flag or the tree's default) where the tree has the switch;
	-- else Path R where it has Path R's runtime, its only renderer; else the world markers (a tree
	-- before Path R). A renderer named by renderer= must be the one that draws.
	local hb_runtime = mod_object._hb_runtime
	local drawing = rawget(mod_object, "_renderer") or (hb_runtime and "r") or "markers"

	if RENDERER == "r" and not hb_runtime then
		error("renderer=r: this Healthbars has no Path R runtime (mod._hb_runtime)")
	elseif RENDERER == "markers" and drawing ~= "markers" then
		error("renderer=markers: this Healthbars has no world-marker renderer (no renderer switch, mod._renderer)")
	elseif RENDERER and RENDERER ~= drawing then
		error("renderer=" .. RENDERER .. ": this Healthbars draws with " .. drawing)
	end

	RENDERER = drawing
	runtime = RENDERER == "r" and hb_runtime or nil

	-- New records start in clear view (los=assume_clear; for the markers see settle_new_markers).
	if runtime and LOS == "assume_clear" then
		runtime.dev.los_assume_clear = true
	end

	-- Trees before the switch have only this order and ignore it.
	if runtime and ORDER == "spawn" then
		runtime.dev.spawn_order = true
	end
else
	RENDERER = RENDERER or "markers"
end

N.bench_info.renderer = RENDERER

-- HUD init after the mod, as in a mission: DMF hooks on HudElementWorldMarkers.init are in place.
create_hud()

-- occupant=compass: the Expedition compass, as a stand-in in the element maps UIHud keeps, its
-- elements by class name and whether each is visible (ui_hud.lua:20, 41, 263-266, 293-306), which
-- the bench's HUD parent then has too, with every element in it. The compass shows and hides itself
-- through _show_compass (hud_element_player_compass.lua:347); the stand-in starts shown and flips
-- it every 3 s, outside the timed span, so a boss HUD that moves out of the compass's way moves
-- down and back up all through the measured frames. The stand-in is neither updated nor drawn.
-- Without the option the HUD parent has no element maps, as before.
local COMPASS_TOGGLE_FRAMES = 180
local compass

if OCCUPANT == "compass" then
	local by_name, visible = {}, {}

	for i = 1, #elements do
		local name = elements[i].__class_name

		by_name[name], visible[name] = elements[i], true
	end

	compass = { __class_name = "HudElementPlayerCompass", _parent = hud_parent, _show_compass = true }
	by_name.HudElementPlayerCompass, visible.HudElementPlayerCompass = compass, true
	hud_parent._elements, hud_parent._currently_visible_elements = by_name, visible
end

-- The fight -----------------------------------------------------------------------------------------
local SCENARIOS = {
	light = { elites = 8, horde = 40 },
	heavy = { elites = 30, horde = 120 },
	extreme = { elites = 80, horde = 200 },
}
local scenario = SCENARIOS[SCENARIO] or error("unknown scenario " .. SCENARIO)
local RADIUS = 40

local spawn_count = 0

local function random_position()
	-- A fight in front: three in four enemies within 4-30 m in a 100 degree arc ahead (+y), the rest
	-- anywhere within 40 m.
	-- Positions follow low-discrepancy sequences, so even a small fight covers the area evenly.
	local r, a

	spawn_count = spawn_count + 1

	local k = spawn_count
	local u1, u2 = (k * 0.6180339887) % 1, (k * 0.4142135624) % 1

	if k % 4 ~= 0 then
		r = 4 + 26 * u2
		a = math.pi * 0.5 + (u1 - 0.5) * 1.74
	else
		r = RADIUS * math.sqrt(0.01 + 0.99 * u2)
		a = u1 * math.pi * 2
	end

	return r * math.cos(a), r * math.sin(a)
end

local function spawn_random(pool)
	local x, y = random_position()

	return spawn(pool[1 + math.floor(rand() * #pool)], x, y)
end

-- Damage events: elites and specials are hit on average every 4 s, horde every 3 s; a hit takes 5-30%.
local ELITE_HIT_RATE = 0.25
local HORDE_HIT_RATE = 0.33
local dying = {}
local hit_count = 0
local raycast_rounds = 0

-- A death as the health system sees it on a client's husk (health_system.lua:71-84): unit_died
-- first, then HEALTH_ALIVE goes. The unit stays two seconds, with its extensions.
local function kill(u)
	u.go.damage = u.go.health
	Managers.event:trigger("unit_died", u)
	HEALTH_ALIVE[u] = nil
	u.extensions.health_system.is_dead = true
	dying[#dying + 1] = { u = u, t = (N.now or 0) + 2 }
end

-- Which attack reports name their unit on a client, with a generator of its own, so the fight is
-- the same either way.
local report_rng = 13579

local function report_rand()
	report_rng = report_rng * 16807 % 2147483647

	return report_rng / 2147483647
end

local function hit(u)
	local damage = u.go.health * rand_range(0.05, 0.3)

	u.go.damage = math.min(u.go.health, u.go.damage + damage)

	local hit_zone, critical = "torso", false

	if FULL then
		hit_count = hit_count + 1
		hit_zone = hit_count % 3 == 0 and "head" or "torso"
		critical = hit_count % 5 == 0
	end

	if not CLIENT then
		u.extensions.health_system:set_last_damaging_unit(player_unit, hit_zone, critical)
	end

	apply_debuffs(u)

	local result = u.go.damage >= u.go.health and "died" or "damaged"
	local report_unit = u
	local report_weakspot, report_critical = false, false

	-- A client gets the reports from the host, which leaves out the unit of a killing blow: by then
	-- the death manager owns it (attack_report_manager.lua:211-226). One in ten other reports names
	-- no unit either, a stand-in for reports that come late or not at all, so that Path R's sweep
	-- has something to find; not with reports=full.
	if CLIENT and (result == "died" or not REPORTS_FULL and report_rand() < 0.1) then
		report_unit = nil
	end

	if REPORTS_FULL then
		report_weakspot, report_critical = hit_zone == "head", critical
	end

	local profile = DAMAGE_PROFILES.default_lasgun_killshot
	-- Only cover=on has a teammate.
	local attacker = N.teammate and u.go_id % 3 ~= 0 and N.teammate or player_unit

	write_attack_report(profile, report_unit, attacker, report_weakspot, damage, result, "ranged", "full",
		report_critical)
	attack_report_manager:add_attack_result(profile, report_unit, attacker, N.vec(0, 1, 0), N.vec(u.x, u.y, 1),
		report_weakspot, damage, result, "ranged", "full", report_critical)

	if result == "died" then
		kill(u)
	end
end

-- Tags (the status configs): every `period` steps of the fight (2 s) one elite or special that was
-- never hit, carries no buff and was never tagged gets Brittleness (rending_debuff, `stacks_min` to
-- `stacks_max` stacks) for its template's duration (5 s), which deals no damage. So an indicator
-- appears on an enemy without a hit, which only a poll of its buffs finds, and ends while nothing
-- else keeps its bar: in the fight, debuffs come only with hits, which show the bar first. Until its
-- `tag_quiet_until` a tagged enemy's hits are held off (world_step), so the end is the tag's alone:
-- Path R shows the bar in full for the 5 s window the end opened and then fades it over 0.35 s; the
-- world markers also fade it at the end, and then show it again. The choice has a generator of its
-- own (`rng`), so the fight is the same as without tags until the first hit a tag holds off.
-- `applied` counts the tags of the run;
-- `shown_status_only` the markers drawn with an active indicator on an enemy never hit, whose bar
-- only the indicator shows, over the measured frames; `active_frames` and `window_frames` the
-- markers of tagged enemies never hit drawn with an alpha above 0, with an active indicator and
-- without one (after the tag's end), over the whole run. One table: the main chunk is at Lua's
-- limit of local variables.
local tags = { period = 120, stacks_min = 2, stacks_max = 6, rng = 86420, steps = 0, applied = 0,
	shown_status_only = 0, active_frames = 0, window_frames = 0, candidates = {} }

local function tag_step(t)
	tags.steps = tags.steps + 1

	if tags.steps % tags.period ~= 0 then
		return
	end

	local candidates, n = tags.candidates, 0

	for i = 1, #units do
		local u = units[i]

		if HEALTH_ALIVE[u] and is_elite_or_special(u.breed) and u.go.damage == 0 and #u.extensions.buff_system._buffs == 0
			and not u.tagged then
			n = n + 1
			candidates[n] = u
		end
	end

	if n > 0 then
		tags.rng = tags.rng * 16807 % 2147483647

		local u = candidates[1 + math.floor(tags.rng / 2147483647 * n)]

		tags.rng = tags.rng * 16807 % 2147483647

		local stacks = tags.stacks_min + math.floor(tags.rng / 2147483647 * (tags.stacks_max - tags.stacks_min + 1))
		-- A timed buff lasts its template's duration (buff.lua:57-61, 579-581), from which the status
		-- engine computes its time left (HealthbarsStatus.lua, S_DURATION).
		local duration = BUFF_TEMPLATES.rending_debuff.duration

		u.extensions.buff_system:_add("rending_debuff", stacks, duration)
		-- Quiet for the tag and 5.7 s more: its end opens the 5 s window at the next poll, within
		-- 0.1 s, and the window's end fades the bar over 0.35 s, so the bar is gone 5.45 s after the
		-- end at the latest (998ccc2's HealthbarMarker.lua, frozen in tests/Healthbars/fixtures/legacy/:
		-- the status poll, the fade below it, and damage_number_settings).
		u.tagged, u.tag_quiet_until = true, t + duration + 5.7
		tags.applied = tags.applied + 1
	end

	for i = 1, n do
		candidates[i] = nil
	end
end

local function remove_unit(u)
	ALIVE[u] = nil
	HEALTH_ALIVE[u] = nil
	POSITION_LOOKUP[u] = nil
	health_extensions[u] = nil
	u.destroyed = true

	for i = #units, 1, -1 do
		if units[i] == u then
			table.remove(units, i)
			break
		end
	end
end

local alive_elites, alive_horde = 0, 0

local function populate()
	alive_elites, alive_horde = 0, 0

	for _, u in ipairs(units) do
		if HEALTH_ALIVE[u] then
			if is_elite_or_special(u.breed) then
				alive_elites = alive_elites + 1
			else
				alive_horde = alive_horde + 1
			end
		end
	end

	for _ = alive_elites + 1, scenario.elites do
		spawn_random(elite_pool)
	end

	for _ = alive_horde + 1, scenario.horde do
		spawn_random(horde_pool)
	end
end

-- Boss bars (boss=N) --------------------------------------------------------------------------------
-- N Plague Ogryns start boss encounters in the first frame. They are not in the fight's unit list:
-- no world marker, no Path R record, no place in the hordes' count, and a generator of their own,
-- so the rest of the fight is the same with and without them. Each is hit like an elite (the same
-- debuff schedule, at the same rate) and loses 1-4% of its health per hit down to 10%. From N = 2
-- on, every 6 s the first boss ends (it dies and leaves) and a new one starts: the bars shift down,
-- and the new boss comes last; with N = 7 the seventh waits in the element's queue and is promoted
-- at each end. What the element calls on a boss: its breed (hud_element_boss_health.lua:99), its
-- boss extension's display name, is_empowered (no) and boss_is_depleted_interrupter (no)
-- (:137-158, 325), its health extension's max health, the difficulty's for its breed, so the name
-- is not "weakened" (:140-146), and its current health percent (:291), its buff extension (:179,
-- 596); no toughness (:171, 326).
-- With marks=N every boss carries, from its start to its end, the buffs of the first N of the
-- bench's grudge mark templates, which never expire. The element's scan then finds N grudge marks
-- (:584-624): it writes their texts, and on a double bar their offset y, in every update
-- (:277-283, 626-649), and Healthbars places its indicators and bars 3 to 6 around them. They are
-- buffs of the bench's own kind with no keyword or stat, so the fight's debuffs and what the
-- indicators show stay the same.
local BOSS_BREED = breeds.chaos_plague_ogryn
local BOSS_CYCLE_FRAMES = 360
local GRUDGE_BUFF_TEMPLATES = {}

for i = 1, MARKS do
	GRUDGE_BUFF_TEMPLATES[i] = { name = "bench_grudge_mark_" .. i }
end

local boss_active = {}
local boss_started = 0
local boss_rng = 97531

local function boss_rand()
	boss_rng = boss_rng * 16807 % 2147483647

	return boss_rng / 2147483647
end

local function new_boss()
	local max_health = Managers.state.difficulty:get_minion_max_health(BOSS_BREED.name)
	local boss = { breed = BOSS_BREED, health = 1, boss = true }

	boss.boss_extension = {
		display_name = function() return BOSS_BREED.display_name end,
		is_empowered = function() return false end,
		boss_is_depleted_interrupter = function() return false end,
	}
	boss.extensions = {
		unit_data_system = { breed = function() return BOSS_BREED end },
		boss_system = boss.boss_extension,
		health_system = {
			max_health = function() return max_health end,
			current_health_percent = function() return boss.health end,
		},
		buff_system = buff_extension(),
	}

	local buffs = boss.extensions.buff_system._buffs

	for i = 1, MARKS do
		local template = GRUDGE_BUFF_TEMPLATES[i]

		buffs[i] = setmetatable({ _template = template, _template_name = template.name,
			_template_context = { stack_count = 1 }, _start = N.now or 0, _start_time = N.now or 0,
			_until = math.huge }, Buff)
	end

	ALIVE[boss] = true
	HEALTH_ALIVE[boss] = true
	boss_started = boss_started + 1

	return boss
end

local function start_boss()
	local boss = new_boss()

	boss_active[#boss_active + 1] = boss
	Managers.event:trigger("boss_encounter_start", boss, boss.boss_extension)
end

local function boss_hit(boss)
	boss.health = math.max(0.1, boss.health - (0.01 + boss_rand() * 0.03))

	local ext = boss.extensions.buff_system

	for i = 1, #DEBUFF_ON_HIT do
		local d = DEBUFF_ON_HIT[i]

		if boss_rand() < d[2] then
			ext:_add(d[1], d[3] + math.floor(boss_rand() * (d[4] - d[3] + 1)), d[5])
		end
	end
end

local function boss_step(frame, dt, t)
	if frame == 1 then
		for _ = 1, BOSS do
			start_boss()
		end
	elseif BOSS >= 2 and frame % BOSS_CYCLE_FRAMES == 0 then
		local first = table.remove(boss_active, 1)

		HEALTH_ALIVE[first] = nil
		Managers.event:trigger("boss_encounter_end", first, first.boss_extension)
		ALIVE[first] = nil
		start_boss()
	end

	for i = 1, #boss_active do
		local boss = boss_active[i]

		if boss_rand() < ELITE_HIT_RATE * dt then
			boss_hit(boss)
		end

		local ext = boss.extensions.buff_system

		if #ext._buffs > 0 then
			ext:_expire(t)
		end
	end
end

local function world_step(dt, t)
	N.now = t

	-- The text configs clear a unit's critical flag at the start of the frame, as the game's health
	-- extensions do in pre_update (health_extension.lua:45-46, husk_health_extension.lua:25-26), so a
	-- critical hit in this step is still flagged when the HUD reads it later in the frame. The other
	-- configs clear it at the end of the step (below), as they always have.
	if TEXT_CONFIG then
		for i = 1, #units do
			units[i].extensions.health_system._was_hit_by_critical_hit_this_render_frame = false
		end
	end

	-- The camera sweeps +-40 degrees around +y and pitches a little.
	camera.rot = N.quat(math.pi * 0.5 + math.sin(t * 0.4) * 0.7, math.sin(t * 0.23) * 0.1)

	for i = 1, #units do
		local u = units[i]

		if HEALTH_ALIVE[u] then
			-- Enemies sway around where they spawned (up to 1.5 m), so positions change every frame
			-- without drifting out of the fight.
			u.x = u.home_x + math.sin(t * 0.9 + u.go_id) * 1.5
			u.y = u.home_y + math.cos(t * 0.7 + u.go_id) * 1.5

			local rate = is_elite_or_special(u.breed) and ELITE_HIT_RATE or HORDE_HIT_RATE

			-- A tagged enemy is not hit while its tag and the window its end opens last (tag_step). The
			-- roll is drawn first all the same; only the status configs tag.
			if rand() < rate * dt and not (u.tag_quiet_until and t < u.tag_quiet_until) then
				hit(u)
			end
		end
	end

	if STATUS_CONFIG then
		tag_step(t)
	end

	for i = 1, #units do
		local ext = units[i].extensions.buff_system

		if #ext._buffs > 0 then
			ext:_expire(t)
		end
	end

	for i = #dying, 1, -1 do
		if dying[i].t <= t then
			remove_unit(dying[i].u)
			table.remove(dying, i)
		end
	end

	populate()

	-- Line-of-sight raycasts return a frame later. Nothing blocks the view, except in full and
	-- full_alt, where a wall stands before every third marker and moves on every 40 rounds. Path R's
	-- rays carry its record (with the unit and a generation) instead of a marker: for them the wall
	-- stands before every third unit and moves on every 40 frames, because Path R casts fewer rays
	-- and in fewer rounds. Walls are a full-config thing, so the two renderers part there anyway.
	if #raycasts > 0 then
		local pending = raycasts

		raycasts = {}
		raycast_rounds = raycast_rounds + 1

		for _, r in ipairs(pending) do
			local marker = r[2][1]
			local blocked = WALLS and type(marker) == "table" and marker.id and (math.floor(raycast_rounds / 40) + marker.id) % 3 == 0

			if WALLS and not blocked and type(marker) == "table" and marker.gen and marker.unit then
				blocked = (math.floor(t / (40 * dt)) + marker.unit.go_id) % 3 == 0
			end

			r[1](0, r[2], blocked and { { nil, nil, nil, { unit = {} } } } or nil)
		end
	end

	if not TEXT_CONFIG then
		for i = 1, #units do
			local ext = units[i].extensions.health_system

			ext._was_hit_by_critical_hit_this_render_frame = false
		end
	end
end

-- Run -------------------------------------------------------------------------------------------------
local WARMUP = 600
local t = 0

-- The frame cost measured is the mod's: its update, attack-report hooks, and the HUD element that
-- draws its bars. The fight simulation runs outside the timed span, apart from the report hooks it calls.
local hook_ticks = 0

-- los=assume_clear for the world markers: a new marker starts as if its first ray had come back
-- clear (its line of sight at 1 and counting from the results from now on). Without it, a marker's
-- line of sight stays at 0 until the world-marker element casts its first ray, which it does only
-- once the marker is in view (hud_element_world_markers.lua:485-491, 820-827), and then fades in
-- at 10/s: a bar that comes into view with its window already open fades in, where Path R, with
-- its records in clear view, shows it at once. With both renderers starting clear, the configs
-- without walls compare without that difference. Runs outside the timed span.
local settled_markers = setmetatable({}, { __mode = "k" })

local function settle_new_markers()
	local markers = world_markers._markers

	for i = 1, #markers do
		local marker = markers[i]

		if not settled_markers[marker] then
			settled_markers[marker] = true
			marker.raycast_initialized = true
			marker.widget.content.line_of_sight_progress = 1
		end
	end
end

if mod_object then
	local orig = AttackReportManager.add_attack_result

	AttackReportManager.add_attack_result = function(...)
		local t0 = now_ticks()

		orig(...)
		hook_ticks = hook_ticks + (now_ticks() - t0)
	end
end

N.counting = false

local frame_ticks = {}
local total_ticks = 0
local counted_frames = 0
local marker_samples, visible_samples = 0, 0
local truth_on_screen, truth_damaged_on_screen = 0, 0
local truth_debuffed_on_screen, truth_debuffs_on_screen = 0, 0
local shown_debuff_bars, shown_debuffs = 0, 0
-- The status engine's counters (HealthbarsStatus.lua) when measuring starts, through the get_status
-- that Path R's runtime hands out (the core's, or the marker template's on a tree up to 998ccc2, so
-- one engine whichever renderer draws), or else a world marker's template's (a tree before Path R,
-- or whose runtime does not hand it out); nil for a tree without the engine.
local status_at_start

-- That get_status (see status_at_start), or nil.
local function engine_getter()
	local hb_runtime = mod_object and mod_object._hb_runtime
	local get_status = hb_runtime and hb_runtime.get_status

	if type(get_status) == "function" then
		return get_status
	end

	for _, m in ipairs(world_markers and world_markers._markers or {}) do
		get_status = m.template and m.template.get_status

		if type(get_status) == "function" then
			return get_status
		end
	end

	return nil
end

local function status_counters()
	local get_status = engine_getter()
	local status = get_status and get_status()
	local counters = status and status.counters

	return counters and { polls = counters.polls, buffs_scanned = counters.buffs_scanned } or nil
end

-- A boss bar counter so far, from the layout's counters (HealthbarsLayout.lua's Layout.counters, the
-- second value of get_status, see engine_getter): boss_writes, the widgets written, or boss_shrinks,
-- the writes whose row was shrunk; nil for a tree without it.
local function boss_counter(name)
	local get_status = engine_getter()

	if get_status then
		local _, layout = get_status()
		local counters = type(layout) == "table" and layout.counters

		return type(counters) == "table" and counters[name] or nil
	end

	return nil
end

local boss_writes_at_start, boss_shrinks_at_start
local boss_update_total, boss_draw_total = 0, 0
-- The boss element's update and draw ticks of every measured frame, for their median and p99: a
-- move of the boss HUD (occupant=compass) or a grudge mark write (marks=N) costs in a few frames,
-- which the mean hides. Sized before the run.
local boss_update_series = BOSS > 0 and require("table.new")(FRAMES, 0) or nil
local boss_draw_series = BOSS > 0 and require("table.new")(FRAMES, 0) or nil
-- Path R's counters, from its runtime's dev_snapshot: each result's name and dev_snapshot's, and
-- their sums over the measured frames (by the result's name), left out for a counter the runtime
-- does not have. One table, as this chunk is at LuaJIT's limit of locals.
local snapshot = {}
local r_sums = {
	names = { { "r_records", "records" }, { "r_candidates", "candidates" }, { "r_bars_drawn", "bars_drawn" },
		{ "r_texts", "texts_drawn" }, { "r_numbers_live", "numbers_live" }, { "r_numbered", "numbered_candidates" },
		{ "r_dps", "dps_reports" }, { "r_status_only", "status_only" },
		{ "r_grid_records", "grid_records" }, { "r_grid_icons", "grid_icons" }, { "r_grid_texts", "grid_texts" },
		{ "r_grid_glyphs", "grid_glyphs" } },
}

for frame = 1, WARMUP + FRAMES do
	t = t + DT

	-- record.lua's frame marks.
	if N.frame_hook then
		N.frame_hook(frame)
	end

	local measuring = frame > WARMUP

	if frame == WARMUP + 1 then
		status_at_start = status_counters()
		boss_writes_at_start, boss_shrinks_at_start = boss_counter("boss_writes"), boss_counter("boss_shrinks")
	end

	hook_ticks = 0
	N.counting = MODE == "count" and measuring
	world_step(DT, t)

	if BOSS > 0 then
		boss_step(frame, DT, t)
	end

	if compass and frame % COMPASS_TOGGLE_FRAMES == 0 then
		compass._show_compass = not compass._show_compass
	end

	if LOS == "assume_clear" and RENDERER == "markers" then
		N.counting = false
		settle_new_markers()
		N.counting = MODE == "count" and measuring
	end

	local t0 = now_ticks()

	if mod_object and mod_object.update then
		mod_object.update(DT)
	end

	hud_frame(DT, t)

	local spent = tonumber(now_ticks() - t0 + hook_ticks)

	N.counting = false

	-- The element catches an error in its update and draw and stops drawing, which must not pass for a fast run.
	if runtime and (runtime.n_failures or 0) > 0 then
		error("the healthbar element stopped after an error, see [mod error] above", 0)
	end

	-- The status configs: the markers of tagged enemies never hit that show, with the tag's indicator
	-- active and after its end, over the whole run as the tags (tag_step).
	if STATUS_CONFIG then
		local markers = world_markers._markers

		for i = 1, #markers do
			local m = markers[i]
			local u, widget = m.unit, m.widget

			if m.draw and u and u.tagged and u.go.damage == 0 and widget and widget.alpha_multiplier > 0 then
				if widget.content.has_active_debuff then
					tags.active_frames = tags.active_frames + 1
				else
					tags.window_frames = tags.window_frames + 1
				end
			end
		end
	end

	if measuring then
		counted_frames = counted_frames + 1
		frame_ticks[counted_frames] = spent
		total_ticks = total_ticks + spent
		boss_update_total = boss_update_total + tonumber(boss_update_ticks)
		boss_draw_total = boss_draw_total + tonumber(boss_draw_ticks)

		if boss_update_series then
			boss_update_series[counted_frames] = tonumber(boss_update_ticks)
			boss_draw_series[counted_frames] = tonumber(boss_draw_ticks)
		end

		marker_samples = marker_samples + #world_markers._markers

		local drawn = 0

		for _, m in ipairs(world_markers._markers) do
			if m.draw then
				drawn = drawn + 1
			end
		end

		visible_samples = visible_samples + drawn

		-- Ground truth: elites and specials alive, within 25 m of the camera and on screen, and how
		-- many of those are damaged.
		local on_screen, damaged_on_screen = 0, 0

		for _, u in ipairs(units) do
			if HEALTH_ALIVE[u] and is_elite_or_special(u.breed) then
				local p = { u.x, u.y, u.z + u.node_heights[7] + 0.4 }
				local dx, dy, dz = p[1] - camera.pos[1], p[2] - camera.pos[2], p[3] - camera.pos[3]

				if dx * dx + dy * dy + dz * dz <= 625 then
					local x, y, depth = N.project(camera, p)

					if depth > 0.1 and x >= 0 and x <= N.screen_w and y >= 0 and y <= N.screen_h then
						on_screen = on_screen + 1

						if u.go.damage > 0 then
							damaged_on_screen = damaged_on_screen + 1

							local num_buffs = #u.extensions.buff_system._buffs

							if num_buffs > 0 then
								truth_debuffed_on_screen = truth_debuffed_on_screen + 1
								truth_debuffs_on_screen = truth_debuffs_on_screen + num_buffs
							end
						end
					end
				end
			end
		end

		-- What the mod showed: markers drawn with an active indicator, and how many indicators.
		for _, m in ipairs(world_markers._markers) do
			local content = m.widget and m.widget.content

			if m.draw and content and content.has_active_debuff then
				shown_debuff_bars = shown_debuff_bars + 1
				-- The status engine's state; a tree before increment 6 kept a list of indicators.
				local status = m.healthbars_status

				shown_debuffs = shown_debuffs + (status and status.n or m.debuffs and #m.debuffs or 0)

				if STATUS_CONFIG and m.unit and m.unit.go.damage == 0 then
					tags.shown_status_only = tags.shown_status_only + 1
				end
			end
		end

		truth_on_screen = truth_on_screen + on_screen
		truth_damaged_on_screen = truth_damaged_on_screen + damaged_on_screen

		if runtime then
			runtime.dev_snapshot(snapshot)

			-- cover=on: the healthbars in view that are faded, or on the way.
			if OPTIONS.cover == "on" and runtime.cover then
				local st = runtime.records

				for i = 1, st.n_recs do
					if st.recs[i].in_view and st.recs[i].cov_p > 0 then
						r_sums.faded = (r_sums.faded or 0) + 1
					end
				end
			end

			for _, name in ipairs(r_sums.names) do
				local value = snapshot[name[2]]

				if value ~= nil then
					r_sums[name[1]] = (r_sums[name[1]] or 0) + value
				end
			end
		end
	end
end

table.sort(frame_ticks)

-- The value at fraction p of a sorted series of ticks, in microseconds.
local function pct_of(series, p)
	return series[math.max(1, math.floor(#series * p))] * TICK_US
end

local function pct(p)
	return pct_of(frame_ticks, p)
end

if boss_update_series then
	table.sort(boss_update_series)
	table.sort(boss_draw_series)
end

local status_at_end = status_at_start and status_counters()
local boss_writes_at_end = boss_writes_at_start and boss_counter("boss_writes")
local boss_shrinks_at_end = boss_shrinks_at_start and boss_counter("boss_shrinks")

local result = {
	mod = WITH_MOD and "Healthbars" or "none",
	scenario = SCENARIO,
	config = CONFIG,
	mode = MODE,
	renderer = RENDERER,
	los = LOS ~= "default" and LOS or nil,
	peer = CLIENT and PEER or nil,
	reports = REPORTS_FULL and REPORTS or nil,
	schedule = OPTIONS.schedule,
	cover = OPTIONS.cover,
	numbers = OPTIONS.numbers,
	r_faded = OPTIONS.cover == "on" and runtime and runtime.cover and (r_sums.faded or 0) / counted_frames or nil,
	r_looks = OPTIONS.cover == "on" and runtime and runtime.cover and runtime.cover.look or nil,
	boss = OPTIONS.boss,
	occupant = OCCUPANT,
	marks = OPTIONS.marks,
	frames = counted_frames,
	mean_us = total_ticks * TICK_US / counted_frames,
	median_us = pct(0.5),
	p95_us = pct(0.95),
	p99_us = pct(0.99),
	markers = marker_samples / counted_frames,
	markers_drawn = visible_samples / counted_frames,
	raycasts = raycast_count,
	truth_on_screen = truth_on_screen / counted_frames,
	truth_damaged_on_screen = truth_damaged_on_screen / counted_frames,
	truth_debuffed_on_screen = truth_debuffed_on_screen / counted_frames,
	truth_debuffs_on_screen = truth_debuffs_on_screen / counted_frames,
	shown_debuff_bars = shown_debuff_bars / counted_frames,
	shown_debuffs = shown_debuffs / counted_frames,
	shown_status_only_bars = STATUS_CONFIG and tags.shown_status_only / counted_frames or nil,
	tags = STATUS_CONFIG and tags.applied or nil,
	tag_active_frames = STATUS_CONFIG and tags.active_frames or nil,
	tag_window_frames = STATUS_CONFIG and tags.window_frames or nil,
	status_polls = status_at_end and status_at_end.polls and (status_at_end.polls - status_at_start.polls) / counted_frames or nil,
	status_buffs = status_at_end and status_at_end.buffs_scanned and
		(status_at_end.buffs_scanned - status_at_start.buffs_scanned) / counted_frames or nil,
	boss_us = BOSS > 0 and (boss_update_total + boss_draw_total) * TICK_US / counted_frames or nil,
	boss_update_us = BOSS > 0 and boss_update_total * TICK_US / counted_frames or nil,
	boss_draw_us = BOSS > 0 and boss_draw_total * TICK_US / counted_frames or nil,
	boss_update_median_us = boss_update_series and pct_of(boss_update_series, 0.5) or nil,
	boss_update_p99_us = boss_update_series and pct_of(boss_update_series, 0.99) or nil,
	boss_draw_median_us = boss_draw_series and pct_of(boss_draw_series, 0.5) or nil,
	boss_draw_p99_us = boss_draw_series and pct_of(boss_draw_series, 0.99) or nil,
	boss_writes = BOSS > 0 and boss_writes_at_end and (boss_writes_at_end - boss_writes_at_start) / counted_frames or nil,
	boss_shrinks = BOSS > 0 and boss_shrinks_at_end and (boss_shrinks_at_end - boss_shrinks_at_start) / counted_frames or
		nil,
}

for _, name in ipairs(r_sums.names) do
	local sum = runtime and r_sums[name[1]]

	result[name[1]] = sum and sum / counted_frames or nil
end

if MODE == "count" then
	local names = {}

	for k in pairs(N.counts) do
		names[#names + 1] = k
	end

	table.sort(names, function(a, b) return N.counts[a] > N.counts[b] end)

	local total = 0
	local parts = {}

	for _, k in ipairs(names) do
		total = total + N.counts[k]
		parts[#parts + 1] = string.format("%s=%.2f", k, N.counts[k] / counted_frames)
	end

	result.natives_per_frame = total / counted_frames
	result.natives = table.concat(parts, " ")
	-- Bars on screen per frame (end caps drawn with an alpha above 0), and the engine calls per frame
	-- for each.
	result.bars_shown = caps_shown / counted_frames
	result.natives_per_bar = caps_shown > 0 and total / caps_shown or nil
end

local keys = { "mod", "scenario", "config", "mode", "renderer", "los", "peer", "reports", "schedule", "cover", "boss", "occupant", "marks", "frames", "mean_us", "median_us", "p95_us", "p99_us", "boss_us", "boss_update_us", "boss_update_median_us", "boss_update_p99_us", "boss_draw_us", "boss_draw_median_us", "boss_draw_p99_us", "boss_writes", "boss_shrinks", "markers", "markers_drawn", "r_records", "r_candidates", "r_bars_drawn", "r_faded", "r_looks", "r_texts", "r_numbers_live", "r_numbered", "r_dps", "r_status_only", "r_grid_records", "r_grid_icons", "r_grid_texts", "r_grid_glyphs", "truth_on_screen", "truth_damaged_on_screen", "truth_debuffed_on_screen", "truth_debuffs_on_screen", "shown_debuff_bars", "shown_debuffs", "shown_status_only_bars", "tags", "tag_active_frames", "tag_window_frames", "status_polls", "status_buffs", "raycasts", "bars_shown", "natives_per_bar", "natives_per_frame", "natives" }
local out = {}

for _, k in ipairs(keys) do
	local v = result[k]

	if v ~= nil then
		out[#out + 1] = string.format(type(v) == "number" and math.floor(v) ~= v and "%s=%.3f" or "%s=%s", k, v)
	end
end

print(table.concat(out, "\t"))
