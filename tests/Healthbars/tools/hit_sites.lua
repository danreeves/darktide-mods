-- The game code behind the hits that restart a client's Time (s) (HealthbarsRenewals.lua): which hit
-- renews which buff is in the appliers' code, not in BuffTemplates, so the template audit cannot see it
-- change. This scan lists that code, and test_audit.lua pins the list (fixtures/hit_sites.lua): a game
-- patch that gives one of the damage profiles to another weapon, or changes an applier, fails there and
-- sends the maintainer to the rules.
--
-- One string per site, sorted, the file relative to the game source:
--   <file> profile <name> x<n>        how often the file names a damage profile of the rules
--   <file> code <definition> | <line>  a line of an applier's definition (Sites.APPLIERS) that says what
--                                      applies which buff when (TELLING), each once
--
-- As a script, from the repository root:
--   luajit tests/Healthbars/tools/hit_sites.lua <game source folder>
-- prints the list in the fixture's form.

local Sites = {}

local WEAPON_BUFFS = "scripts/settings/buff/weapon_buff_templates.lua"
local CHECKS = "scripts/settings/buff/helper_functions/check_proc_functions.lua"
local PHOSPHOR_PISTOL = "scripts/settings/equipment/weapon_templates/phosphor_pistol/settings_templates/"

-- The definitions the rules follow from: { file, the definition's first line, plain text }.
Sites.APPLIERS = {
	{ WEAPON_BUFFS, "templates.phosphor_burn_on_ranged = {" },
	{ WEAPON_BUFFS, "templates.phosphor_rending_on_ranged = {" },
	{ CHECKS, "CheckProcFunctions.on_damaging_attack_result = function (params, template_data, template_context, t)" },
	{ PHOSPHOR_PISTOL .. "phosphor_pistol_explosion_templates.lua",
		"explosion_templates.phosphor_pistol_backblast = {" },
	{ PHOSPHOR_PISTOL .. "phosphor_pistol_hitscan_templates.lua",
		"hitscan_templates.phosphor_pistol_p1_m1_hitscan = {" },
	{ PHOSPHOR_PISTOL .. "phosphor_pistol_hitscan_templates.lua",
		"hitscan_templates.phosphor_pistol_p1_m2_hitscan = {" },
}

-- What such a line contains, plain text; the rest is effects, sounds, ranges and brackets.
local TELLING = { "buff_name", "buff_template_name", "damage_profile", "proc", "stacks", "explosion_template", "explode_", "return" }

local function telling(line)
	for i = 1, #TELLING do
		if line:find(TELLING[i], 1, true) then
			return true
		end
	end

	return false
end

-- The sites in `files`, a list of { path relative to the game source, text }, for the damage profile
-- names `profiles` (a list), with `appliers` (default Sites.APPLIERS). Returns the sorted list of strings.
function Sites.scan_texts(files, profiles, appliers)
	local sites, tracked, text_of = {}, {}, {}

	for i = 1, #profiles do
		tracked[profiles[i]] = true
	end

	for _, file in ipairs(files) do
		local counts = {}

		text_of[file[1]] = file[2]

		for word in file[2]:gmatch("[%a_][%w_]*") do
			if tracked[word] then
				counts[word] = (counts[word] or 0) + 1
			end
		end

		for name, n in pairs(counts) do
			sites[#sites + 1] = string.format("%s profile %s x%d", file[1], name, n)
		end
	end

	for _, applier in ipairs(appliers or Sites.APPLIERS) do
		local path, first = applier[1], applier[2]
		local name = first:match("^(%S+)")
		local inside, seen = false, {}

		for line in ((text_of[path] or "") .. "\n"):gmatch("([^\n]*)\n") do
			if line == first then
				inside = true
			elseif inside and line:find("^%S") then
				break
			elseif inside and telling(line) and not seen[line] then
				seen[line] = true
				sites[#sites + 1] = string.format("%s code %s | %s", path, name, (line:gsub("^%s+", "")))
			end
		end

		if not inside then
			sites[#sites + 1] = string.format("%s code %s | not found", path, name)
		end
	end

	table.sort(sites)

	return sites
end

-- The damage profiles of the mod's rules (Renewals.SOURCES), each once, sorted.
function Sites.profiles(Renewals)
	local profiles, seen = {}, {}

	for _, source in ipairs(Renewals.SOURCES) do
		for name in pairs(source[2]) do
			if not seen[name] then
				seen[name] = true
				profiles[#profiles + 1] = name
			end
		end
	end

	table.sort(profiles)

	return profiles
end

local HEADER = [[
-- The game code behind the hits that restart a client's Time (s), as tools/hit_sites.lua finds it in
-- the game source (1.14.3); test_audit.lua pins its scan to this list. A difference is a game patch
-- that uses one of the damage profiles elsewhere or changes an applier: check the rules of
-- HealthbarsRenewals.lua against it, then write the list again:
--   luajit tests/Healthbars/tools/hit_sites.lua <game source> > tests/Healthbars/fixtures/hit_sites.lua
]]

-- The fixture's text for a list of sites.
function Sites.fixture(sites)
	local lines = { HEADER .. "\nreturn {" }

	for i = 1, #sites do
		lines[#lines + 1] = string.format("\t%q,", sites[i])
	end

	lines[#lines + 1] = "}"

	return table.concat(lines, "\n") .. "\n"
end

if arg and arg[0] and arg[0]:match("hit_sites%.lua$") and arg[1] then
	local root = arg[0]:gsub("[/\\]?tests[/\\]Healthbars[/\\]tools[/\\]hit_sites%.lua$", "")

	root = root == "" and "" or root .. "/"
	-- The game's table.clear, which the mod file takes at load.
	table.clear = table.clear or require("table.clear")

	local Renewals = dofile(root .. "Healthbars/scripts/mods/Healthbars/HealthbarsRenewals.lua")
	local files = dofile(root .. "tests/Healthbars/tools/renewal_sites.lua").files(arg[1])

	io.stdout:setvbuf("full")
	io.write(Sites.fixture(Sites.scan_texts(files, Sites.profiles(Renewals))))
end

return Sites
