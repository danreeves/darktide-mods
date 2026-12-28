-- The game's renewal call sites of the templates whose Time (s) the status engine counts on a client
-- (increment 14's timer model, HealthbarsStatus.lua). A client is not told when the server renews a
-- buff at its stack cap, or when an applier at its own maximum calls
-- refresh_duration_of_stacking_buff (scripts/extension_systems/buff/buff_extension_base.lua:614-651;
-- scripts/settings/buff/buff_utils.lua:48-86), so the rules of HealthbarsRenewals.lua must know every
-- applier that a hit shows (at which stacks: a rule's from and to), and the registry's silent_at the
-- lowest maximum below a template's cap of a source with hits. Those maxima are game data in the appliers'
-- code (weapon actions, blessings, talents), not in BuffTemplates, so the template audit cannot see them
-- change. This scan lists the sites, and test_audit.lua pins the list (fixtures/renewal_sites.lua): a game
-- patch that adds, removes or changes one fails there and sends the maintainer to the rules, silent_at
-- and the caps.
--
-- One string per site, sorted, the file relative to the game source:
--   <file> refresh <definition> | <guard>  a call of refresh_duration_of_stacking_buff: the definition
--                                          it sits in and the nearest if or elseif above it
--   <file> name <template> x<n>            how often the file names a tracked template in a string
--   <file> max <template> <expression>     a proc's target_buff_data for a tracked template: its
--                                          max_stacks (blessings' ranks override it at run time)
--   <file> toxin_max_stacks <expression>   the tox grenade's maximum and its talent setting
--   <file> local <line>                    a local maximum (local max...stacks... = ...) in a
--                                          definition that calls it, or at the top of its file
--   <file> talent <path> = <value>         a talent setting such a definition reads for a stack
--                                          count (talent_settings.<path> ending in ...stacks), its
--                                          value found in scripts/settings/talent/
-- Maxima computed at run time (a weapon's burn stat, a blessing's rank) are pinned as these sites,
-- and the in-game census measures them.
--
-- As a script, from the repository root:
--   luajit tests/Healthbars/tools/renewal_sites.lua <game source folder>
-- prints the list in the fixture's form, for the timed templates of HealthbarsStatus.lua's registry.

local Sites = {}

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

local function read(path)
	local file = assert(io.open(path, "rb"))
	local text = file:read("*a"):gsub("\r\n", "\n")

	file:close()

	return text
end

local function lines_of(text)
	local lines = {}

	for line in (text .. "\n"):gmatch("([^\n]*)\n") do
		lines[#lines + 1] = line
	end

	return lines
end

local function indent(line)
	return #line:match("^(\t*)")
end

local function squeeze(line)
	return (line:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " "))
end

-- The definition line `i` sits in: the nearest line above that starts a template, a function or a
-- table field holding one, at the indentation of a file's top level or one tab; its name, and the
-- lines it spans (to the next line at its indentation or less).
local function definition(lines, i)
	local depth = indent(lines[i])

	for j = i - 1, 1, -1 do
		local line = lines[j]

		if line ~= "" and indent(line) < depth then
			local name = line:match("^%s*([%w_%.%[%]\"]+)%s*=%s*{") or line:match("^%s*local function ([%w_%.:]+)") or
				line:match("^%s*function ([%w_%.:]+)") or line:match("^%s*([%w_%.%[%]\"]+)%s*=%s*function") or
				line:match("^%s*local ([%w_]+)%s*=%s*function")

			if name and indent(line) <= 1 then
				local last = i

				while lines[last + 1] and (lines[last + 1] == "" or indent(lines[last + 1]) > indent(line)) do
					last = last + 1
				end

				-- A function field of a template: the template's name first.
				for k = j - 1, indent(line) == 1 and 1 or 0, -1 do
					local outer = indent(lines[k]) == 0 and lines[k]:match("^([%w_%.%[%]\"]+)%s*=")

					if outer then
						name = outer .. "." .. name

						break
					end
				end

				return name, j, last + 1
			end

			depth = math.min(depth, indent(line))
		end
	end

	return "?", i, i
end

-- The nearest if or elseif above line `i`, at most 12 lines up.
local function guard(lines, i)
	for j = i - 1, math.max(1, i - 12), -1 do
		local line = squeeze(lines[j])

		if line:match("^if ") or line:match("^elseif ") then
			return line
		end
	end

	return "-"
end

-- A proc's max_stacks in the same table as its internal_buff_name on line `i` (the lines at the same
-- indentation, up and down to the table's ends).
local function table_max(lines, i)
	local depth = indent(lines[i])
	local max

	local function at(j)
		local line = lines[j]

		if not line or (line ~= "" and indent(line) < depth) then
			return false
		end

		if indent(line) == depth then
			max = max or line:match("^%s*max_stacks%s*=%s*([^,]+),")
		end

		return true
	end

	local j = i

	while at(j) do
		j = j - 1
	end

	j = i + 1

	while at(j) do
		j = j + 1
	end

	return max or "-"
end

-- The value of talent setting `path` (a.b.c: the table a holds the table b, which holds c), searched
-- in the talent settings' text by indentation; nil if not found.
local function talent_value(talent_lines, path)
	local keys = {}

	for key in path:gmatch("[^%.]+") do
		keys[#keys + 1] = key
	end

	for _, lines in ipairs(talent_lines) do
		for i = 1, #lines do
			if lines[i]:match("^%s*" .. keys[1] .. "%s*=%s*{") then
				local depth, k = indent(lines[i]), 2
				local j = i + 1

				while lines[j] and (lines[j] == "" or indent(lines[j]) > depth) do
					local key, value = lines[j]:match("^%s*([%w_]+)%s*=%s*(.-),?$")

					if key == keys[k] then
						if k == #keys then
							return value
						end

						depth, k = indent(lines[j]), k + 1
					end

					j = j + 1
				end
			end
		end
	end

	return nil
end

-- The sites in `files`, a list of { path relative to the game source, text } in path order, for the
-- template names `names` (a list). Returns the sorted list of strings.
function Sites.scan_texts(files, names)
	local tracked = {}

	for i = 1, #names do
		tracked[names[i]] = true
	end

	local talent_lines = {}

	for _, file in ipairs(files) do
		if file[1]:find("^scripts/settings/talent/") then
			talent_lines[#talent_lines + 1] = lines_of(file[2])
		end
	end

	local sites = {}

	for _, file in ipairs(files) do
		local relative, text = file[1], file[2]
		local lines = lines_of(text)
		-- The lines of the definitions that call refresh_duration_of_stacking_buff.
		local spans = {}

		for i = 1, #lines do
			local line = lines[i]

			-- A call, not the method's definition or its interface.
			if line:find(":refresh_duration_of_stacking_buff(", 1, true) then
				local name, first, last = definition(lines, i)

				spans[#spans + 1] = { first, last }
				sites[#sites + 1] = string.format("%s refresh %s | %s", relative, name, guard(lines, i))
			end

			local name = line:match('internal_buff_name%s*=%s*"([%w_]+)"')

			if name and tracked[name] then
				sites[#sites + 1] = string.format("%s max %s %s", relative, name, table_max(lines, i))
			end

			local toxin = line:match("toxin_max_stacks%s*=%s*([^,]+),")

			if toxin then
				sites[#sites + 1] = string.format("%s toxin_max_stacks %s", relative, toxin)
			end
		end

		local counts, order = {}, {}

		for name in text:gmatch('"([%w_]+)"') do
			if tracked[name] then
				if not counts[name] then
					order[#order + 1] = name
				end

				counts[name] = (counts[name] or 0) + 1
			end
		end

		for _, name in ipairs(order) do
			sites[#sites + 1] = string.format("%s name %s x%d", relative, name, counts[name])
		end

		-- The maxima those definitions take: their local maxima, and the talent settings they read; a
		-- file's own top-level ones too.
		local seen = {}

		if #spans > 0 then
			spans[#spans + 1] = { 1, #lines, top = true }
		end

		for _, span in ipairs(spans) do
			for i = span[1], span[2] do
				local line = lines[i]

				if line and not seen[i] and (not span.top or indent(line) == 0) then
					seen[i] = true

					if line:match("^%s*local [%w_]*max[%w_]*stacks[%w_]*%s*=") then
						sites[#sites + 1] = string.format("%s local %s", relative, squeeze(line))
					end

					for reference in line:gmatch("talent_settings[%w_]*%.([%w_%.]*stacks)") do
						sites[#sites + 1] = string.format("%s talent %s = %s", relative, reference,
							tostring(talent_value(talent_lines, reference)))
					end
				end
			end
		end
	end

	table.sort(sites)

	return sites
end

-- The game's Lua files below `source_root` (the folder that holds the game's `scripts`), in path order:
-- a list of { path relative to it, text }.
function Sites.files(source_root)
	local root = source_root:gsub("[/\\]+$", "") .. "/"
	local files = {}

	for _, path in ipairs(lua_files(root .. "scripts/")) do
		files[#files + 1] = { path:gsub("\\", "/"):match("(scripts/.*)$") or path, read(path) }
	end

	return files
end

-- The sites below `source_root`, as Sites.scan_texts.
function Sites.scan(source_root, names)
	return Sites.scan_texts(Sites.files(source_root), names)
end

-- The template names whose sites matter: every source of the registry's DoTs and timed entries.
function Sites.names(registry)
	local names, seen = {}, {}

	for _, entry in ipairs(registry) do
		if entry.category == "dot" or entry.time ~= nil then
			for _, source in ipairs(entry.sources or {}) do
				if not seen[source[1]] then
					seen[source[1]] = true
					names[#names + 1] = source[1]
				end
			end
		end
	end

	table.sort(names)

	return names
end

-- What fixtures/renewal_sites.lua says above its list.
local HEADER = [[
-- The game's renewal call sites of the templates whose Time (s) the status engine counts on a client,
-- as tools/renewal_sites.lua finds them in the game source (1.14.3); test_audit.lua pins its scan to
-- this list. A difference is a game patch that adds, removes or changes an applier: check it against the
-- rules of HealthbarsRenewals.lua (from, to, a new applier's rule) and its maximum against
-- HealthbarsStatus.lua's silent_at and the template's cap (a client is not told of a renewal at an
-- applier's maximum below the cap, buff_extension_base.lua:614-651), then write the list again:
--   luajit tests/Healthbars/tools/renewal_sites.lua <game source> > tests/Healthbars/fixtures/renewal_sites.lua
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

if arg and arg[0] and arg[0]:match("renewal_sites%.lua$") and arg[1] then
	local root = (arg[0]:gsub("[/\\]?tests[/\\]Healthbars[/\\]tools[/\\]renewal_sites%.lua$", ""))
	local Status = dofile((root == "" and "" or root .. "/") .. "Healthbars/scripts/mods/Healthbars/HealthbarsStatus.lua")

	io.write(Sites.fixture(Sites.scan(arg[1], Sites.names(Status.DEFAULT_REGISTRY))))
end

return Sites
