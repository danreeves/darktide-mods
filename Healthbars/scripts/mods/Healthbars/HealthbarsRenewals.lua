-- The renewals a client can only see as hits. The server tells no client when it renews a buff at its
-- stack cap or at an applier's own maximum (the timer model, HealthbarsStatus.lua), but it reports
-- every attack on a living enemy to every client (attack.lua:391-396; attack_report_manager.lua:
-- 147-158, 211-242), so a hit that renews an effect restarts its countdown there. This file holds
-- which hit renews which source and notes those hits in the enemies' status states;
-- HealthbarsStatus.lua counts from them, HealthbarsRecords.lua reads the reports.
--
-- Like the status engine it reads only Lua's built-ins; what it needs arrives through Renewals.init.
-- HealthbarsCore.lua loads it once and hands it to the engine and to Path R.
--
--   Renewals.SLOT, Renewals.SLOTS   a source's place in a state's `hits` (by buff template), their number
--   Renewals.note(st, entry, t)     one attack report on the enemy of state `st`
--   Renewals.BOSS_STATES            the boss bars' states by unit
--   Renewals.reset()                a game session's units are let go
--   Renewals.SOURCES                the rules as written (for the tests)

local Renewals = {}

local error = error
local pairs = pairs
local rawget = rawget
local string_format = string.format
local table_clear = table.clear
local type = type

-- When a hit with a damage profile renews: always, or only when it dealt damage, the condition of an
-- on_damaging_attack_result proc (check_proc_functions.lua:469-471).
local ANY_HIT, DAMAGING_HIT = 1, 2

-- The sources with hits, in slot order: the buff template, and the damage profiles whose hits renew it
-- (by their name in DamageProfileTemplates). Game data from the appliers' code, which test_audit.lua
-- pins.
local SOURCES = {
	-- Only the Phosphor Blast Pistol applies it. A shot renews it on a target it damages, a proc of
	-- phosphor_burn_on_ranged (weapon_buff_templates.lua:2440-2455; its other conditions follow from the
	-- profile, which only that pistol's shots have, phosphor_pistol_hitscan_templates.lua:18, 40); the
	-- shot's backblast renews it on every living enemy it reaches, whatever the damage, which is 0 by
	-- design, and also behind a shield (phosphor_pistol_explosion_templates.lua:12-22;
	-- weapon_system.lua:335-339, 451-479).
	{ "phosphor_burn", {
		phosphor_pistol_m1_m1_dmg = DAMAGING_HIT,
		phosphor_pistol_backblast_explosion = ANY_HIT,
	} },
	-- The same pistol's Brittleness: the shot alone (phosphor_rending_on_ranged,
	-- weapon_buff_templates.lua:2456-2471).
	{ "phosphor_rending_debuff", { phosphor_pistol_m1_m1_dmg = DAMAGING_HIT } },
}

local SLOT = {}

for slot = 1, #SOURCES do
	SLOT[SOURCES[slot][1]] = slot
end

Renewals.SOURCES = SOURCES
Renewals.SLOT = SLOT
Renewals.SLOTS = #SOURCES

-- The status states of the boss bars' targets, by unit: a boss normally has no healthbar entry whose
-- state could take the hit. HealthbarsCore.lua enters a state at each of its polls; reset empties the
-- table.
local BOSS_STATES = {}

Renewals.BOSS_STATES = BOSS_STATES

-- By damage profile (the table a client's report holds, attack_report_manager.lua:154-155): what its
-- hits renew, slots and conditions in parallel, { n =, slot = {}, when = {} }. False until the first
-- report a client looks up, so a host never builds it.
local BY_PROFILE = false
local DAMAGE_PROFILES, LOG

-- Resolves SOURCES against the game's profiles. One the game no longer has: its row is off, with one
-- log line.
local function compile()
	local profiles = DAMAGE_PROFILES()

	BY_PROFILE = {}

	for slot = 1, #SOURCES do
		local name, rows = SOURCES[slot][1], SOURCES[slot][2]

		for profile_name, when in pairs(rows) do
			local profile = type(profiles) == "table" and rawget(profiles, profile_name)

			if profile then
				local rules = BY_PROFILE[profile]

				if not rules then
					rules = { n = 0, slot = {}, when = {} }
					BY_PROFILE[profile] = rules
				end

				local n = rules.n + 1

				rules.n, rules.slot[n], rules.when[n] = n, slot, when
			elseif LOG then
				LOG(string_format("Healthbars: the game has no damage profile %s; Time (s) does not see its hits " ..
					"renew %s", profile_name, name))
			end
		end
	end

	return BY_PROFILE
end

-- deps:
--   damage_profiles()   returns the game's DamageProfileTemplates; called once, at the first report a
--                       client looks up
--   log(message)        where a damage profile the game no longer has is reported (optional)
function Renewals.init(deps)
	if type(deps) ~= "table" or type(deps.damage_profiles) ~= "function" then
		error("Renewals.init: deps.damage_profiles (a function) is required", 2)
	end

	DAMAGE_PROFILES, LOG = deps.damage_profiles, deps.log
	BY_PROFILE = false
end

-- One attack report `entry` (AttackReportManager's ring) on the enemy of status state `st`, dated
-- gameplay time `t`: writes st.hits[slot] for every source it renews, whether the enemy has it or not.
-- A hit older than the buff's own start counts for nothing (the timer model), so a report that arrives
-- before the stack it applied, and one left from an earlier burn, do no harm.
function Renewals.note(st, entry, t)
	local rules = (BY_PROFILE or compile())[entry.damage_profile]

	-- Most reports: other weapons, and the DoTs' own ticks.
	if not rules then
		return
	end

	local hits, slot, when = st.hits, rules.slot, rules.when
	local damaging = entry.attack_result == "damaged" and (entry.damage or 0) > 0

	for k = 1, rules.n do
		if damaging or when[k] == ANY_HIT then
			hits[slot[k]] = t
		end
	end
end

-- Lets every unit of the game session go (HealthbarsRecords.lua's bind and wipe).
function Renewals.reset()
	table_clear(BOSS_STATES)
end

return Renewals
