-- The options stay valid DMF options, and every setting of the last release keeps its id, widget
-- type, default value, dropdown values and numeric range, so saved settings keep working.

local function load(t)
	local Settings = dofile(t.root .. "tests/Healthbars/support/settings.lua")
	local data, localization = Settings.load(t.Env)

	return Settings, data, localization
end

local function sorted(list)
	table.sort(list)

	return table.concat(list, ", ")
end

return {
	{ "setting ids are unique", function(t)
		local Settings, data = load(t)
		local seen, duplicates = {}, {}

		Settings.walk(data.options.widgets, function(widget)
			local id = widget.setting_id

			if id then
				if seen[id] then
					duplicates[#duplicates + 1] = id
				end

				seen[id] = true
			end
		end)

		t.eq(sorted(duplicates), "", "duplicate setting ids")
	end },

	{ "every setting and dropdown option has an English text", function(t)
		local Settings, data, localization = load(t)
		local missing = {}

		local function check(key)
			local entry = localization[key]

			if not (entry and entry.en) then
				missing[#missing + 1] = tostring(key)
			end
		end

		Settings.walk(data.options.widgets, function(widget)
			check(widget.title or widget.setting_id)

			for i = 1, #(widget.options or {}) do
				check(widget.options[i].text)
			end
		end)

		t.eq(sorted(missing), "", "texts without an English entry")
	end },

	{ "the settings of 26.10.24 keep their id, type, default, values and range", function(t)
		local Settings, data = load(t)
		local released = dofile(t.root .. "tests/Healthbars/fixtures/settings_26_10_24.lua")
		local current = {}

		for _, entry in ipairs(Settings.describe(data)) do
			current[entry.id] = entry
		end

		for _, old in ipairs(released) do
			local new = current[old.id]

			t.ok(new, "setting " .. old.id .. " was removed")
			t.eq(new.type, old.type, old.id .. " type")
			t.same(new.default, old.default, old.id .. " default")
			t.same(new.range, old.range, old.id .. " range")

			if old.options then
				local values = {}

				for i = 1, #new.options do
					values[new.options[i]] = true
				end

				for i = 1, #old.options do
					t.ok(values[old.options[i]], old.id .. " lost the dropdown value " .. old.options[i])
				end
			end
		end
	end },
}
