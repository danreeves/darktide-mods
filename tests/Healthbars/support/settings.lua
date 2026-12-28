-- Walks the mod's DMF option widgets and describes each setting by id: its widget type, default
-- value, dropdown option values and numeric range. Used by test_settings.lua and by
-- tools/dump_settings.lua, which writes the fixture of a released version.

local Settings = {}

function Settings.load(Env)
	local env = Env.new()

	env.mod._localization = env:load("Healthbars/scripts/mods/Healthbars/Healthbars_localization.lua")

	local data = env:load("Healthbars/scripts/mods/Healthbars/Healthbars_data.lua")

	return data, env.mod._localization
end

-- Calls fn(widget, parent) for every widget, depth first.
function Settings.walk(widgets, fn, parent)
	for i = 1, #widgets do
		local widget = widgets[i]

		fn(widget, parent)

		if widget.sub_widgets then
			Settings.walk(widget.sub_widgets, fn, widget)
		end
	end
end

function Settings.describe(data)
	local result = {}

	Settings.walk(data.options.widgets, function(widget)
		if widget.setting_id then
			local entry = {
				id = widget.setting_id,
				type = widget.type,
				default = widget.default_value,
			}

			if widget.options then
				entry.options = {}

				for i = 1, #widget.options do
					entry.options[i] = widget.options[i].value
				end
			end

			if widget.range then
				entry.range = { widget.range[1], widget.range[2] }
			end

			result[#result + 1] = entry
		end
	end)

	table.sort(result, function(a, b)
		return a.id < b.id
	end)

	return result
end

local function literal(value)
	if type(value) == "string" then
		return string.format("%q", value)
	elseif type(value) == "table" then
		local parts = {}

		for i = 1, #value do
			parts[i] = literal(value[i])
		end

		return "{ " .. table.concat(parts, ", ") .. " }"
	end

	return tostring(value)
end

-- A Lua source text that returns the descriptions.
function Settings.to_lua(descriptions, header)
	local lines = { header, "return {" }

	for i = 1, #descriptions do
		local d = descriptions[i]
		local fields = { "id = " .. literal(d.id), "type = " .. literal(d.type) }

		if d.default ~= nil then
			fields[#fields + 1] = "default = " .. literal(d.default)
		end

		if d.options then
			fields[#fields + 1] = "options = " .. literal(d.options)
		end

		if d.range then
			fields[#fields + 1] = "range = " .. literal(d.range)
		end

		lines[#lines + 1] = "\t{ " .. table.concat(fields, ", ") .. " },"
	end

	lines[#lines + 1] = "}"

	return table.concat(lines, "\n") .. "\n"
end

return Settings
