-- The game's blessings that apply a source of HealthbarsRenewals.lua, and whether the mod's rules take the
-- same hits as the game: each blessing's own trait, buff, check and proc functions, loaded offline from a copy of
-- the game's Lua source, against Renewals.note, hit by hit. test_audit.lua pins the output
-- (fixtures/blessings.lua): a game patch that adds, removes or changes such a blessing fails there. Then
-- check the rules (HealthbarsRenewals.lua's BLESSING_HITS above all) and write the list again:
--   luajit tests/Healthbars/tools/blessings.lua <game source folder> > tests/Healthbars/fixtures/blessings.lua
--
-- One string per line of the list:
--   <source> <buff template> at <n>/<n>/<n>/<n>   the stacks at which the game renews the source, by tier (a
--                                                 line per source for the blessing that names several by a list)
--   <buff template> <hit> at <n>: game <yes/no>, mod <yes/no>    a hit on which they differ
--   <weapon> has two blessings of <source>        of which the mod keeps one
--   not loaded: <file>                            a game file these need that failed offline
-- A hit's enemy is staggered and burning and a shot is a charged one, which the mod does not ask. A weapon with a
-- blessing that applies a DoT has that one too, and its hits are also the DoT's ticks. The attacker is the own
-- player, with and without the buff that a blessing asks for (required_buff), which a client does not know of others.
--
-- It puts stand-ins into this process's globals (tools/game_loader.lua), so it runs as a process of its own.

if jit then
	jit.off()
end

local root = (arg and arg[0] or ""):gsub("[/\\]?tests[/\\]Healthbars[/\\]tools[/\\]blessings%.lua$", "")

root = root == "" and "" or root .. "/"

local source_root = assert(arg and arg[1], "usage: luajit tests/Healthbars/tools/blessings.lua <game source>")

source_root = source_root:gsub("[/\\]+$", "") .. "/"
table.clear = require("table.clear")

-- The mod's file, before the game's utilities change Lua's tables.
local Renewals = dofile(root .. "Healthbars/scripts/mods/Healthbars/HealthbarsRenewals.lua")
local Game = dofile(root .. "tests/Healthbars/tools/game_loader.lua")(source_root)
local is_proxy = Game.is_proxy

-- A unit is its extensions by system.
local function has_extension(unit, system)
	return unit and unit[system]
end

rawset(_G, "ScriptUnit", { has_extension = has_extension, extension = has_extension })
-- No switch of the developers' is on.
rawset(_G, "DevParameters", {})

local MinionState = Game.load("scripts/utilities/minion_state")

local function yes()
	return true
end

MinionState.is_minion, MinionState.is_staggered, MinionState.is_burning = yes, yes, yes

local proc_events = Game.load("scripts/settings/buff/buff_settings").proc_events
local BuffTemplates = Game.load("scripts/settings/buff/buff_templates")
local TraitTemplates = Game.load("scripts/settings/equipment/weapon_traits/weapon_trait_templates")
local Profiles = Game.load("scripts/settings/damage/damage_profile_templates")

-- The hits of a weapon in hand: a damage profile, its attack type, the weapons that make it (patterns of
-- their traits' names) and its damage type (by default one no check asks for), of every kind the rules tell apart.
local GUNS = { "bolter", "plasmagun", "lasgun", "laspistol", "stubber", "phosphor", "rippergun", "gauntlet", "thumper",
	"forcestaff_p[134]" }
local HITS = { { "light_combatsword_linesman", "melee", { "" } }, { "light_combatsword_linesman", "push", { "" } },
	{ "heavy_powersword_active", "melee", { "" } }, { "default_lasgun_killshot", "ranged", GUNS },
	{ "default_flamer_assault", "ranged", { "_flamer_p" } }, { "default_warpfire_assault", "ranged", { "forcestaff_p2" } },
	{ "forcesword_force_slash_middle", "ranged", { "forcesword_2h" } },
	{ "close_gauntlet_demolitions", "explosion", { "gauntlet", "thumper" } },
	{ "default_force_staff_demolition", "explosion", { "forcestaff" } },
	{ "powermaul_explosion", "explosion", { "powermaul" } },
	{ "powermaul_p3_pushfollow_special", "shout", { "powermaul_p3" } },
	{ "powermaul_shield_block_special", nil, { "powermaul_shield" } } }

-- The crowbar's own hits with its special on.
for name, action in pairs(Game.load("scripts/settings/equipment/weapon_templates/crowbars/crowbar_p1_m1").actions) do
	if name:find("_special$") and action.damage_profile then
		HITS[#HITS + 1] = { action.damage_profile.name, "melee", { "crowbar" }, action.damage_type }
	end
end

-- The DoTs that blessings apply, with the profiles of their ticks, and each trait that applies one by its
-- weapon and DoT.
local TICKS = { bleed = "bleeding", flamer_assault = "burning", warp_fire = "warpfire" }
local dot_traits = {}

local function family_of(trait_name)
	return trait_name:match("^weapon_trait_bespoke_(.-_p%d+)_") or trait_name
end

for trait_name, trait in pairs(TraitTemplates) do
	for buff_name in pairs(type(trait) == "table" and not is_proxy(trait) and trait.buffs or {}) do
		local target = (BuffTemplates[buff_name] or {}).target_buff_data
		local dot = target and target.internal_buff_name

		if type(dot) == "string" and TICKS[dot] then
			dot_traits[family_of(trait_name) .. " " .. dot] = trait_name
		end
	end
end

local ITEM, DOT = "the item", "its DoT's blessing"
local definitions = { [ITEM] = {}, [DOT] = {} }
local item, attacker, components

Renewals.init({
	damage_profiles = function()
		return Profiles
	end,
	blessing_data = function()
		return TraitTemplates, { get_cached = function()
			return definitions
		end }, BuffTemplates
	end,
	has_extension = has_extension,
})

components = {
	inventory = { wielded_slot = "slot_primary" },
	slot_primary = {},
	weapon_action = {},
}
-- The buff that the blessing asks of the attacker, or nil.
local held

attacker = {
	buff_system = {
		has_buff_using_buff_template = function(_, name)
			return name == held
		end,
		current_stacks = function(_, name)
			return name == held and 1 or 0
		end,
	},
	unit_data_system = { read_component = function(_, name)
		return components[name]
	end },
	visual_loadout_system = { item_from_slot = function()
		return item
	end },
}

-- An enemy with `stacks` of `source`, whose buffs note its renewal: of its time alone, or a stack added at the
-- cap (buff_extension_base.lua:614-651). `others`: the stacks of what the game's hit has added beside it.
local enemy = { source = "", stacks = 0, cap = 0, renewed = false, others = {} }

enemy.buff_system = {
	current_stacks = function(_, name)
		return name == enemy.source and enemy.stacks or enemy.others[name] or 0
	end,
	refresh_duration_of_stacking_buff = function(_, name)
		enemy.renewed = enemy.renewed or name == enemy.source
	end,
	add_internally_controlled_buff_with_stacks = function(_, name, stacks)
		enemy.renewed = enemy.renewed or name == enemy.source and stacks > 0 and enemy.stacks == enemy.cap

		if name ~= enemy.source then
			enemy.others[name] = stacks
		end
	end,
}
rawset(_G, "HEALTH_ALIVE", { [enemy] = true })

-- Whether the game's buff `template` renews `source` at `n` stacks, at most `cap`, with the hit.
local function game_takes(template, override, source, n, cap, hit)
	local events = template.proc_events
	local flamer = events[proc_events.on_direct_flamer_hit] and (hit.damage_profile.name:find("^default_flamer") or
		hit.damage_profile.name:find("^default_warpfire")) ~= nil
	local context = { unit = attacker, item = item, item_slot_name = "slot_primary", template = template,
		template_override_data = override, buff_extension = attacker.buff_system }
	local data = { inventory_component = components.inventory }

	enemy.source, enemy.stacks, enemy.cap, enemy.renewed = source, n, cap, false
	table.clear(enemy.others)
	template.start_func(data, context)

	if (events[proc_events.on_hit] or flamer) and
			not (template.conditional_proc_func and not template.conditional_proc_func(data, context)) and
			not (template.check_proc_func and not template.check_proc_func(hit, data, context, 0)) then
		template.proc_func(hit, data, context, 0)
	end

	return enemy.renewed
end

local state = { hits = {}, seen_n = {} }

-- Whether the mod renews `slot` at `n` stacks with the hit, which the game has made before (game_takes).
local function mod_takes(slot, n, hit)
	for k = 1, Renewals.SLOTS do
		state.hits[k], state.seen_n[k] = false, 0
	end

	state.seen_n[slot] = n
	Renewals.note(state, hit, 1)

	return state.hits[slot] == 1
end

-- Every hit of HITS, with and without a critical strike, a weakspot, damage and the weapon's special on, and each
-- tick of `dot`, the DoT of the weapon's second blessing (or nil), which is neither a critical strike nor on a
-- weakspot.
local function each_hit(trait_name, dot, fn)
	local function vary(profile_name, attack_type, damage_type, count)
		for flags = 0, count - 1 do
			local damage, active = flags % 2 * 60, math.floor(flags / 2) % 2 == 1
			local crit, weakspot = math.floor(flags / 4) % 2 == 1, flags >= 8
			local profile = Profiles[profile_name]

			components.slot_primary.special_active = active
			components.weapon_action.current_action_name = attack_type == "explosion" and "action_trigger_explosion" or
				"action_shoot"

			fn({ damage_profile = profile, attack_type = attack_type, damage = damage, attack_result = "damaged",
				is_critical_strike = crit, hit_weakspot = weakspot, attacking_unit = attacker, attacked_unit = enemy,
				attacking_item = item, weapon_special = profile.weapon_special,
				charge_level = (attack_type == "ranged" or attack_type == "explosion") and 1 or nil,
				damage_type = damage_type or "metal_slashing_light" }, profile_name .. " (" .. tostring(attack_type) .. ")",
				(crit and " crit" or "") .. (weakspot and " weakspot" or "") .. (damage > 0 and " damage" or "") ..
				(active and " active" or ""))
		end
	end

	for _, kind in ipairs(HITS) do
		local made = false

		for _, weapon in ipairs(kind[3]) do
			made = made or trait_name:find(weapon) ~= nil
		end

		vary(kind[1], kind[2], kind[4], made and 16 or 0)
	end

	if dot then
		vary(TICKS[dot], "buff", TICKS[dot], 4)
	end
end

local lines, families = {}, {}

-- One blessing, the buff `buff_name` of the trait `trait_name` with `tiers`, as an applier of `source`.
local function compare_blessing(trait_name, tiers, buff_name, source)
	local template, slot = BuffTemplates[buff_name], Renewals.SLOT[source]
	local required = template.target_buff_data.required_buff
	local cap = BuffTemplates[source].max_stacks_cap or BuffTemplates[source].max_stacks
	local family = family_of(trait_name)
	local maxima, differences = {}, {}

	if families[family .. source] then
		lines[#lines + 1] = family .. " has two blessings of " .. source
	end

	families[family .. source] = true
	definitions[ITEM].trait = trait_name

	for tier = 1, 4 do
		local override = tiers[tier] or {}

		local function compare(hit, kind, flags)
			for n = 1, cap do
				local game, mod = game_takes(template, override, source, n, cap, hit), mod_takes(slot, n, hit)

				if game then
					maxima[tier] = maxima[tier] and maxima[tier] ~= n and "several" or n
				end

				if game ~= mod then
					local key = kind .. (required and not held and " without its buff" or "") .. " at " .. n .. ": game " ..
						(game and "yes" or "no") .. ", mod " .. (mod and "yes" or "no")

					differences[key] = differences[key] or (flags == "" and " plain" or flags)
				end
			end
		end

		for with_buff = required and 0 or 1, 1 do
			held = with_buff == 1 and required or nil
			item = { name = trait_name, traits = { { id = ITEM, rarity = tier } } }
			each_hit(trait_name, nil, compare)

			for dot in pairs(TICKS) do
				definitions[DOT].trait = dot_traits[family .. " " .. dot]

				if definitions[DOT].trait then
					item = { name = trait_name, traits = { { id = ITEM, rarity = tier }, { id = DOT, rarity = tier } } }
					each_hit(trait_name, dot, compare)
				end
			end
		end
	end

	for tier = 1, 4 do
		maxima[tier] = tostring(maxima[tier] or "never")
	end

	lines[#lines + 1] = source .. " " .. buff_name .. " at " .. table.concat(maxima, "/")

	for difference, flags in pairs(differences) do
		lines[#lines + 1] = buff_name .. " " .. difference .. " (first:" .. flags .. ")"
	end
end

for trait_name, trait in pairs(TraitTemplates) do
	for buff_name, tiers in pairs(type(trait) == "table" and not is_proxy(trait) and trait.buffs or {}) do
		local target = (BuffTemplates[buff_name] or {}).target_buff_data
		local sources = target and target.internal_buff_name

		for _, source in ipairs(type(sources) == "table" and not is_proxy(sources) and sources or { sources }) do
			if type(source) == "string" and Renewals.SLOT[source] then
				compare_blessing(trait_name, tiers, buff_name, source)
			end
		end
	end
end

for _, failure in ipairs(Game.failures) do
	if failure:find("buff", 1, true) or failure:find("trait", 1, true) or failure:find("damage_profile", 1, true) then
		lines[#lines + 1] = "not loaded: " .. failure
	end
end

table.sort(lines)
print("-- The blessings that apply a source of HealthbarsRenewals.lua and the hits on which the mod's rules and the")
print("-- game's differ, as tools/blessings.lua finds them in the game source (1.14.3; its head says what each line")
print("-- means and how to write this list again).")
print("return {")

for i = 1, #lines do
	print(string.format("\t%q,", lines[i]))
end

print("}")
