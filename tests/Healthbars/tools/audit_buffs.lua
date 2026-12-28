-- Lists the game's buff templates that look like a damage over time, an increase of the damage an
-- enemy takes, or rending (Brittleness), and that the status indicators do not track: the
-- candidates to review after a game patch (regression test UT-17). A template on the list is not
-- necessarily missing from the indicators: player buffs carry the same stats and keywords, and the
-- review decides.
--
-- What makes a candidate:
--   dot           one of the keywords bleeding, burning, warpfire_burning, toxin (in its keywords or
--                 conditional keywords)
--   damage_taken  one of the stats damage_taken_modifier, damage_taken_multiplier,
--                 melee_damage_taken_modifier, melee_damage_taken_multiplier,
--                 ranged_damage_taken_multiplier, warp_damage_taken_multiplier,
--                 non_warp_damage_taken_multiplier (in any of its stat tables)
--   rending       the stat rending_multiplier
-- Tracked are the templates the status engine's registry names (Status.tracked_templates).
--
-- Offline, from the repository root, against a copy of the game's Lua source (the folder that
-- holds `scripts`; default: the HB_GAME_SOURCE environment variable):
--
--   luajit tests/Healthbars/tools/audit_buffs.lua ../Darktide-Source-Code
--
-- It prints one line per candidate (category, name, file:line, why), sorted, then a summary. It
-- reads the text of scripts/settings/buff/: each `templates.<name> = ...` with the lines up to the
-- next statement at the start of a line; a later `templates.<name>.<field> ...` adds to <name>; a
-- template made by table.clone, table.merge or table.add_missing of another one also counts what
-- that one has. Keywords are read only from keyword tables and stats only from stat tables, so a
-- condition that merely tests a keyword does not count. A template built by a function call shows
-- only what the call's own text names; the live mode sees every template as the game built it.
--
-- In the running game, through LuaExec's dt-cli (written for checkpoint C, not run yet):
--
--   { printf 'return (function(...)\n'; cat tests/Healthbars/tools/audit_buffs.lua; printf '\nend)()\n'; } \
--     | "$DTCLI" exec --stdin
--
-- It reads the live BuffTemplates, gets the loaded Healthbars' status engine from the marker
-- template the world-marker element holds on a build up to 998ccc2 (template.get_status), or else
-- from Path R's runtime, which hands out the same function, the core's on later builds
-- (get_mod("Healthbars")._hb_runtime.get_status, as hb_bench.lua's marker_get_status does), and
-- returns { candidates = { { category, name, why }, ... }, templates = n, tracked = n }, or
-- { error = text }. The runtime is there from the mod's load, so this works on any build with it.
--
-- As a library (test_audit.lua): dofile returns the Audit table when the file is not the script
-- being run.

local Audit = {}

Audit.DOT_KEYWORDS = { bleeding = true, burning = true, warpfire_burning = true, toxin = true }
Audit.DAMAGE_TAKEN_STATS = {
	damage_taken_modifier = true,
	damage_taken_multiplier = true,
	melee_damage_taken_modifier = true,
	melee_damage_taken_multiplier = true,
	ranged_damage_taken_multiplier = true,
	warp_damage_taken_multiplier = true,
	non_warp_damage_taken_multiplier = true,
}
Audit.RENDING_STATS = { rending_multiplier = true }

-- The marker template's name (HealthbarMarker.lua, up to 998ccc2), the key of the world-marker
-- element's _marker_templates.
local MARKER_TYPE = "custom_healthbar"

local function template_of(templates, name)
	local template = templates[name]

	if not template then
		template = { name = name, keywords = {}, stats = {}, texts = {} }
		templates[name] = template
	end

	return template
end

-- Keywords and stats named in a template's text, only inside its keyword and stat tables
-- (`keywords = { ... }`, `conditional_keywords = { ... }`, `stat_buffs = { ... }`,
-- `conditional_stat_buffs = { ... }`, `lerped_stat_buffs = { ... }`, ...) or in an assignment to one
-- of their elements.
local function read_text(template, text)
	for block in text:gmatch("keywords%s*=%s*(%b{})") do
		for keyword in block:gmatch("keywords%.([%w_]+)") do
			template.keywords[keyword] = true
		end
	end

	for keyword in text:gmatch("keywords%b[]%s*=%s*[%w_]*keywords%.([%w_]+)") do
		template.keywords[keyword] = true
	end

	for block in text:gmatch("stat_buffs%s*=%s*(%b{})") do
		for stat in block:gmatch("stat_buffs%.([%w_]+)") do
			template.stats[stat] = true
		end
	end

	for stat in text:gmatch("stat_buffs%[[%w_]*stat_buffs%.([%w_]+)%]%s*=") do
		template.stats[stat] = true
	end
end

-- Adds the templates defined in one file's text to `templates`. `path` is how the file is named in
-- the report (relative to the game source).
function Audit.scan_text(path, text, templates)
	local current, line_number = nil, 0

	for line in (text .. "\n"):gmatch("([^\n]*)\n") do
		line_number = line_number + 1
		line = line:gsub("\r$", "")

		local name, rest = line:match("^templates%.([%w_]+)%s*=%s*(.*)$")

		if not name then
			name, rest = line:match('^templates%["([%w_]+)"%]%s*=%s*(.*)$')
		end

		if name then
			current = template_of(templates, name)

			if not current.source then
				current.source = path .. ":" .. line_number
			end

			-- A copy of another template: table.clone(templates.x), table.merge(..., templates.x), ...
			local base = rest:match("^table%.[%w_]+%(.-templates%.([%w_]+)")

			if base and base ~= name then
				current.base = current.base or base
			end

			current.texts[#current.texts + 1] = rest
		else
			local owner = line:match("^templates%.([%w_]+)[%.%[]")

			if owner then
				current = template_of(templates, owner)
				current.texts[#current.texts + 1] = line
			elseif line:match("^[%a_]") then
				-- Another statement at the start of a line ends the template ("}" closes it).
				current = nil
			elseif current then
				current.texts[#current.texts + 1] = line
			end
		end
	end
end

-- Reads every template's texts once all files are in.
local function finish(templates)
	for _, template in pairs(templates) do
		read_text(template, table.concat(template.texts, "\n"))
		template.texts = nil
	end
end

-- The game's Lua files below `folder`, sorted.
local function lua_files(folder)
	local command

	if package.config:sub(1, 1) == "\\" then
		command = 'dir /s /b /a-d "' .. folder:gsub("/", "\\") .. '*.lua" 2>nul'
	else
		command = "find '" .. folder .. "' -type f -name '*.lua' 2>/dev/null"
	end

	local pipe = assert(io.popen(command, "r"))
	local files = {}

	for line in pipe:lines() do
		line = line:gsub("\r$", "")

		if line ~= "" then
			files[#files + 1] = line
		end
	end

	pipe:close()
	table.sort(files)

	return files
end

-- Scans scripts/settings/buff/ of the game source at `source_root`. Returns the templates by name
-- ({ name, source = "file:line", keywords = set, stats = set, base = name or nil }) and the number
-- of files read.
function Audit.scan(source_root)
	local root = source_root:gsub("[/\\]+$", "") .. "/"
	local files = lua_files(root .. "scripts/settings/buff/")
	local templates = {}

	for _, file_path in ipairs(files) do
		local file = assert(io.open(file_path, "rb"))
		local text = file:read("*a")

		file:close()

		local relative = file_path:gsub("\\", "/"):match("(scripts/settings/buff/.*)$") or file_path

		Audit.scan_text(relative, text, templates)
	end

	finish(templates)

	return templates, #files
end

Audit.finish = finish

-- The templates the status engine tracks, as a set.
function Audit.tracked(Status)
	local tracked = {}

	for name in pairs(Status.tracked_templates({})) do
		tracked[name] = true
	end

	return tracked
end

-- What a template has, with what its bases have (a copy keeps its base's fields until it changes
-- them; the scan cannot tell a replaced table from a changed one, so it counts both).
local function collect(templates, template, keywords, stats, depth)
	for keyword in pairs(template.keywords) do
		keywords[keyword] = true
	end

	for stat in pairs(template.stats) do
		stats[stat] = true
	end

	local base = template.base and templates[template.base]

	if base and depth < 16 then
		collect(templates, base, keywords, stats, depth + 1)
	end
end

local function sorted_keys(set, filter)
	local list = {}

	for key in pairs(set) do
		if filter[key] then
			list[#list + 1] = key
		end
	end

	table.sort(list)

	return list
end

-- The untracked templates with a DoT keyword, a damage-taken stat or a rending stat, sorted by
-- category and name: { category, name, source, why }.
function Audit.candidates(templates, tracked)
	local list = {}

	for name, template in pairs(templates) do
		if not tracked[name] then
			local keywords, stats = {}, {}

			collect(templates, template, keywords, stats, 0)

			local checks = {
				{ "dot", "keyword", sorted_keys(keywords, Audit.DOT_KEYWORDS) },
				{ "damage_taken", "stat", sorted_keys(stats, Audit.DAMAGE_TAKEN_STATS) },
				{ "rending", "stat", sorted_keys(stats, Audit.RENDING_STATS) },
			}

			for _, check in ipairs(checks) do
				if #check[3] > 0 then
					list[#list + 1] = {
						category = check[1],
						name = name,
						source = template.source or "?",
						why = check[2] .. " " .. table.concat(check[3], ", ") .. (template.base and " (via " ..
							template.base .. ")" or ""),
					}
				end
			end
		end
	end

	table.sort(list, function(a, b)
		if a.category ~= b.category then
			return a.category < b.category
		end

		return a.name < b.name
	end)

	return list
end

-- The mod's status engine, loaded from the repository at `root` with stand-in settings (none on)
-- and keywords: enough for its registry and tracked_templates.
function Audit.load_status(root)
	require("table.clear")
	require("table.new")

	local chunk = assert(loadfile(root .. "Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua"))
	local Status = chunk()

	Status.init({
		setting = function()
			return nil
		end,
		mod = {},
		buff_settings = {
			keywords = { electrocuted = "electrocuted", weapon_malfunction = "weapon_malfunction" },
			group_keywords = {},
			group_to_keywords = {},
		},
		providers = {
			stagger = function()
				return false
			end,
		},
		log = function() end,
	})

	return Status
end

-- In the running game: the live templates and the loaded Healthbars' engine.
function Audit.live()
	local BuffTemplates = require("scripts/settings/buff/buff_templates")
	local ui = Managers and Managers.ui
	local hud = ui and ui:get_hud()
	local element = hud and hud:element("HudElementWorldMarkers")
	local marker_templates = element and element._marker_templates
	local template = marker_templates and marker_templates[MARKER_TYPE]
	local get_status = template and template.get_status

	if type(get_status) ~= "function" then
		local healthbars = get_mod("Healthbars")
		local runtime = healthbars and rawget(healthbars, "_hb_runtime")

		get_status = runtime and rawget(runtime, "get_status")
	end

	if type(get_status) ~= "function" then
		return { error = "no Healthbars status engine: the world markers hold no Healthbars template with " ..
			"get_status, and Healthbars has no Path R runtime that hands it out" }
	end

	local templates, count = {}, 0

	for name, buff_template in pairs(BuffTemplates) do
		if type(buff_template) == "table" then
			local entry = { name = name, keywords = {}, stats = {}, source = "live" }

			for _, field in ipairs({ "keywords", "conditional_keywords" }) do
				local keywords = buff_template[field]

				if type(keywords) == "table" then
					for i = 1, #keywords do
						entry.keywords[keywords[i]] = true
					end
				end
			end

			for _, field in ipairs({ "stat_buffs", "conditional_stat_buffs", "lerped_stat_buffs",
				"conditional_lerped_stat_buffs" }) do
				local stats = buff_template[field]

				if type(stats) == "table" then
					for stat in pairs(stats) do
						entry.stats[stat] = true
					end
				end
			end

			templates[name] = entry
			count = count + 1
		end
	end

	local tracked = Audit.tracked((get_status()))
	local tracked_count = 0

	for _ in pairs(tracked) do
		tracked_count = tracked_count + 1
	end

	local list = Audit.candidates(templates, tracked)
	local candidates = {}

	for i = 1, #list do
		candidates[i] = { list[i].category, list[i].name, list[i].why }
	end

	return { candidates = candidates, templates = count, tracked = tracked_count }
end

-- Offline: prints the candidates and a summary; returns the exit code.
function Audit.main(root, source_root)
	if not source_root or source_root == "" then
		io.stderr:write("usage: luajit tests/Healthbars/tools/audit_buffs.lua <game source> (or set HB_GAME_SOURCE)\n")

		return 2
	end

	local templates, files = Audit.scan(source_root)
	local tracked = Audit.tracked(Audit.load_status(root))
	local list = Audit.candidates(templates, tracked)
	local count, tracked_count, by_category = 0, 0, { dot = 0, damage_taken = 0, rending = 0 }

	for _ in pairs(templates) do
		count = count + 1
	end

	for _ in pairs(tracked) do
		tracked_count = tracked_count + 1
	end

	for _, candidate in ipairs(list) do
		by_category[candidate.category] = by_category[candidate.category] + 1
		print(string.format("%s\t%s\t%s\t%s", candidate.category, candidate.name, candidate.source, candidate.why))
	end

	print(string.format("audit: files=%d templates=%d tracked=%d candidates=%d dot=%d damage_taken=%d rending=%d", files,
		count, tracked_count, #list, by_category.dot, by_category.damage_taken, by_category.rending))

	return 0
end

local script = rawget(_G, "arg") and type(arg[0]) == "string" and arg[0]:match("audit_buffs%.lua$")

if script then
	if jit then
		jit.off()
	end

	local root = arg[0]:gsub("[/\\]?tests[/\\]Healthbars[/\\]tools[/\\]audit_buffs%.lua$", "")

	root = root == "" and "" or root .. "/"
	os.exit(Audit.main(root, arg[1] or os.getenv("HB_GAME_SOURCE")))
elseif rawget(_G, "Managers") and not rawget(_G, "arg") then
	return Audit.live()
end

return Audit
