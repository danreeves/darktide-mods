-- The options stay valid DMF options, and every setting of the last release keeps its id, widget
-- type, default value, dropdown values and numeric range, so saved settings keep working (UT-03).
-- Sanctification's settings (increment 13): its options, its icon and colours against
-- Healthbars.lua's, and its texts in the 12 languages with the game's term or each language's own
-- (UT-20). Increment 14's (#159): Time (s) for Bleed, Burn and Toxin, Warpfire's display setting,
-- every display default kept, and the setting's text in the 12 languages (UT-20). The checkbox for an
-- estimate's "~": its place, default and tooltip, and both texts in the 12 languages. The healthbars'
-- width (#191): its place, range and step, and both texts in the 12 languages. The warning before an
-- effect's end (#160): its switch and slider, and their texts in the 12 languages with each effect's name. Fade
-- healthbars behind other enemies (#192): its switch, off by default, and the slider under it, hidden with it, and
-- their texts in the 12 languages. The texts' sizes, colours, animation and limit (increment 18b): place, order,
-- defaults that are the game's colours, hidden with their switches, and their texts in the 12 languages. The
-- DoT and debuff page's three groups, and the enemies' switches hidden while their feature is off under
-- General. Each enemy's settings under a heading with its name, and the enemies of a group sorted by it.
-- Settings of 26.10.24 and older on load (UT-06), and the settings cache (UT-07).

local MOD_DIR = "Healthbars/scripts/mods/Healthbars/"
local LANGUAGES = { "en", "de", "it", "es", "pl", "pt-br", "ja", "ko", "zh-cn", "zh-tw", "ru", "fr" }
local TERM_KEY = "loc_term_glossary_dauntless_holy_debuff"
local PENANCES = "content/ui/materials/hud/interactions/icons/penances"

-- Sanctification's term in each language, as the game's 1.14.1 texts give it.
local FALLBACK = {
	en = "Sanctification", de = "Heiligung", it = "Santificazione", es = "Santificación", pl = "Uświęcenie",
	["pt-br"] = "Santificação", ja = "聖別", ko = "성화", ["zh-cn"] = "圣化", ["zh-tw"] = "聖化", ru = "Освящение",
	fr = "Sanctification",
}

-- The three titles with each language's own term.
local TITLES = {
	sanctification = {
		en = "Show Sanctification", de = "Heiligung anzeigen", it = "Mostra la Santificazione",
		es = "Mostrar la Santificación", pl = "Pokaż Uświęcenie", ["pt-br"] = "Exibir a Santificação", ja = "聖別を表示",
		ko = "성화 표시", ["zh-cn"] = "显示圣化", ["zh-tw"] = "顯示聖化", ru = "Показывать Освящение",
		fr = "Afficher la Sanctification",
	},
	sanctification_display = {
		en = "Sanctification display", de = "Anzeige der Heiligung", it = "Visualizzazione della Santificazione",
		es = "Visualización de la Santificación", pl = "Wyświetlanie: Uświęcenie",
		["pt-br"] = "Exibição da Santificação", ja = "聖別表示", ko = "성화 표시 방식", ["zh-cn"] = "圣化显示",
		["zh-tw"] = "聖化顯示", ru = "Отображение: Освящение", fr = "Affichage de la Sanctification",
	},
	sanctification_color_option = {
		en = "Choose Sanctification color", de = "Farbe der Heiligung auswählen",
		it = "Scegli il colore della Santificazione", es = "Elegir el color de la Santificación",
		pl = "Wybierz kolor: Uświęcenie", ["pt-br"] = "Escolher a cor da Santificação", ja = "聖別の色を選択",
		ko = "성화 색상 선택", ["zh-cn"] = "选择圣化颜色", ["zh-tw"] = "選擇聖化顏色", ru = "Выбрать цвет: Освящение",
		fr = "Choisir la couleur de la Sanctification",
	},
}

local COLOR_OPTIONS = { "sanctification_color_option_one", "sanctification_color_option_two",
	"sanctification_color_option_three" }

local function load(t)
	local Settings = dofile(t.root .. "tests/Healthbars/support/settings.lua")
	local data, localization = Settings.load(t.Env)

	return Settings, data, localization
end

local function sorted(list)
	table.sort(list)

	return table.concat(list, ", ")
end

-- The localization as DMF loads it into an environment with `options` (language, localize).
local function load_localization(t, options)
	local env = t.Env.new(options)

	env.mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")

	return env.mod._localization, env
end

-- `text` with `term` in place of the language's own term, which occurs once in it.
local function with_term(text, lang, term)
	local first, last = text:find(FALLBACK[lang], 1, true)

	assert(first and not text:find(FALLBACK[lang], last + 1, true), text)

	return text:sub(1, first - 1) .. term .. text:sub(last + 1)
end

-- The option widget with `setting_id`, and its parent.
local function widget_of(Settings, data, setting_id)
	local found, parent

	Settings.walk(data.options.widgets, function(widget, p)
		if widget.setting_id == setting_id then
			found, parent = widget, p
		end
	end)

	return found, parent
end

-- mod.textures and mod.colors as Healthbars.lua builds them with `settings`.
local function healthbars(t, settings)
	local env = t.Env.new({ settings = settings })

	env.mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")
	env:load(MOD_DIR .. "Healthbars.lua")

	return env.mod
end

-- The upvalue `name` of a function.
local function upvalue(fn, name)
	for i = 1, 60 do
		local n, value = debug.getupvalue(fn, i)

		if n == name then
			return value
		elseif not n then
			error("no upvalue " .. name)
		end
	end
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

	{ "the settings beyond 26.10.24's are Sanctification's three, Warpfire's display, the estimates' ~, the healthbars' width and each enemy's own, Outlined numbers, the warning before an effect's end with its seconds, the fade behind other enemies with its opacity, the numbers of the boss bars, and the twelve of the texts, with their defaults (UT-03)",
		function(t)
		local Settings, data = load(t)
		local released = {}
		local added = {}

		for _, old in ipairs(dofile(t.root .. "tests/Healthbars/fixtures/settings_26_10_24.lua")) do
			released[old.id] = true
		end

		local own, enemies = {}, 0

		for _, entry in ipairs(Settings.describe(data)) do
			local breed, feature = entry.id:match("^(.-)(_own_healthbar_width)$")

			if not breed then
				breed, feature = entry.id:match("^(.-)(_healthbar_width)$")
			end

			if breed then
				t.ok(released[breed .. "_enabled"], entry.id)
				own[feature] = (own[feature] or 0) + 1
				t.eq(entry.default, feature == "_healthbar_width" and 100 or false, entry.id)
			elseif not released[entry.id] then
				added[entry.id] = entry.default
			elseif entry.id:match("_show_healthbar$") then
				enemies = enemies + 1
			end
		end

		t.ok(enemies >= 3)
		t.same(own, { _own_healthbar_width = enemies, _healthbar_width = enemies }, "each enemy has both")
		t.same(added, { sanctification = true, sanctification_display = "stacks",
			sanctification_color_option = "sanctification_color_option_one", warpfire_display = "stacks",
			show_time_estimate_symbol = true, healthbar_width_scale = 100, outlined_numbers = "off",
			expiry_warning = true, expiry_warning_seconds = 2, fade_covered_healthbars = false,
			covered_healthbar_opacity = 40, boss_healthbar_numbering = "digits", damage_number_animation = "full", damage_number_limit = "all",
			damage_number_normal_size = 100, damage_number_normal_color = { 255, 255, 255, 255 },
			damage_number_critical_size = 100, damage_number_critical_color = { 255, 255, 165, 0 },
			damage_number_weakspot_size = 100, damage_number_weakspot_color = { 255, 255, 255, 0 },
			dps_report_size = 100, dps_report_color = { 255, 255, 255, 255 },
			info_label_size = 100, info_label_color = { 255, 255, 255, 255 } })

		local features = t.Env.new():load(MOD_DIR .. "HealthbarsEnemyFeatures.lua")

		t.eq(features.schema_version, 2, "no settings migration")
	end },

	{ "Sanctification's options: on by default after Phosphor Burn, its display and its colour dropdown", function(t)
		local Settings, data = load(t)
		local checkbox, group = widget_of(Settings, data, "sanctification")
		local mod = healthbars(t)

		t.ok(checkbox, "no sanctification setting")
		t.eq(checkbox.type, "checkbox")
		t.eq(checkbox.default_value, true)
		t.eq(checkbox.tooltip, nil)

		-- After Phosphor Burn's checkbox, before Warpfire's, in the DoT and debuff tab.
		local siblings = group.sub_widgets
		local at

		for i = 1, #siblings do
			if siblings[i] == checkbox then
				at = i
			end
		end

		t.eq(siblings[at - 1].setting_id, "phosphor_burn")
		t.eq(siblings[at + 1].setting_id, "warpfire")
		t.eq(#checkbox.sub_widgets, 2)

		local display, colour = checkbox.sub_widgets[1], checkbox.sub_widgets[2]
		local default = mod.colors.sanctification

		t.eq(display.setting_id, "sanctification_display")
		t.eq(display.type, "dropdown")
		t.eq(display.default_value, "stacks")
		t.eq(#display.options, 3)

		for i, expected in ipairs({ { "display_stacks", "stacks" }, { "display_time", "time" },
			{ "display_icon_only", "icon_only" } }) do
			local option = display.options[i]

			t.eq(option.text, expected[1])
			t.eq(option.value, expected[2])
			t.eq(option.icon, PENANCES)
			t.same(option.icon_colour, default, option.value .. ": option one's colour")
		end

		t.eq(colour.setting_id, "sanctification_color_option")
		t.eq(colour.type, "dropdown")
		t.eq(colour.default_value, "sanctification_color_option_one")
		t.eq(#colour.options, 3)

		for i, value in ipairs(COLOR_OPTIONS) do
			local option = colour.options[i]

			t.eq(option.text, value)
			t.eq(option.value, value)
			t.eq(option.icon, PENANCES)
			t.same(option.icon_colour, healthbars(t, { sanctification_color_option = value }).colors.sanctification,
				value .. ": Healthbars.lua's colour")
		end

		t.same(colour.options[1].icon_colour, default, "the default is option one")
	end },

	{ "every DoT and debuff dropdown shows its indicator's icon, and the colour Healthbars.lua gives it", function(t)
		local Settings, data = load(t)
		local Status = dofile(t.root .. "tests/Healthbars/support/status_engine.lua").new(t).Status
		local mod = healthbars(t)
		-- The colour dropdowns: each option is its own colour.
		local owner = { warpfire_color_option = "warpfire", sanctification_color_option = "sanctification" }
		local checked = 0

		for i = 1, Status.COUNT do
			local entry = Status.REGISTRY[i]

			for _, field in ipairs({ "mode", "layout", "dot_display" }) do
				if entry[field] then
					owner[entry[field][1]] = entry.id
				end
			end
		end

		Settings.walk(data.options.widgets, function(widget)
			local id = owner[widget.setting_id]

			if widget.type ~= "dropdown" or not id then
				return
			end

			for _, option in ipairs(widget.options) do
				local label = widget.setting_id .. " " .. tostring(option.value)

				t.eq(option.icon, mod.textures[id], label .. ": the icon")
				t.ok(option.icon_style.color == option.icon_colour, label .. ": the style's colour")

				if widget.setting_id == "warpfire_color_option" or
					widget.setting_id == "sanctification_color_option" then
					t.same(option.icon_colour, healthbars(t, { [widget.setting_id] = option.value }).colors[id], label)
				elseif mod.colors[id] then
					t.same(option.icon_colour, mod.colors[id], label .. ": the colour")
				end

				checked = checked + 1
			end
		end)

		t.ok(checked >= 40, "options checked: " .. checked)
	end },

	{ "Time (s) for Bleed, Burn and Toxin and Warpfire's display: the option last in the entry's icon and colour, Warpfire's display before its colour, every display default kept, no tooltip (UT-03, #159)",
		function(t)
		local Settings, data = load(t)
		local mod = healthbars(t)
		local defaults = {}

		-- Every display dropdown's default: db47550's (increment 13), and Warpfire's new one, its stacks
		-- as before. None has a tooltip (decision D4): players learn "~" from its own setting's, and "?" from
		-- the README.
		Settings.walk(data.options.widgets, function(widget)
			if widget.setting_id and widget.setting_id:match("_display$") then
				defaults[widget.setting_id] = widget.default_value
				t.eq(widget.tooltip, nil, widget.setting_id .. ": a tooltip")
			end
		end)

		t.same(defaults, { bleed_display = "stacks", chordclaw_bleed_display = "stacks", burn_display = "stacks",
			phosphor_burn_display = "icon_only", sanctification_display = "stacks", warpfire_display = "stacks",
			toxin_display = "stacks", brittleness_indicator_display = "icon_text", stagger_display = "time",
			skullcrusher_display = "stacks", thunderstrike_display = "stacks", melee_damage_taken_display = "icon_only",
			damage_taken_display = "icon_text", empyric_shock_display = "stacks" })

		-- Bleed, Burn and Toxin: Time (s) after their two options, in their icon and colour.
		for _, case in ipairs({ { "bleed_display", "bleed" }, { "burn_display", "burn" }, { "toxin_display", "toxin" } }) do
			local widget = widget_of(Settings, data, case[1])
			local values = {}

			for i, option in ipairs(widget.options) do
				values[i] = option.value
			end

			t.same(values, { "stacks", "icon_only", "time" }, case[1])

			local option = widget.options[3]

			t.eq(option.text, "display_time", case[1])
			t.eq(option.icon, mod.textures[case[2]], case[1] .. ": the icon")
			t.same(option.icon_colour, mod.colors[case[2]], case[1] .. ": the colour")
		end

		-- Warpfire: its display first, then its colour, as Sanctification's; Stacks and Time (s) in
		-- Warpfire's icon and its default colour (option three).
		local checkbox = widget_of(Settings, data, "warpfire")
		local default_colour = healthbars(t, { warpfire_color_option = "warpfire_color_option_three" }).colors.warpfire

		t.eq(#checkbox.sub_widgets, 2)

		local display, colour = checkbox.sub_widgets[1], checkbox.sub_widgets[2]

		t.eq(display.setting_id, "warpfire_display")
		t.eq(display.type, "dropdown")
		t.eq(display.default_value, "stacks")
		t.eq(#display.options, 2)

		for i, expected in ipairs({ { "display_stacks", "stacks" }, { "display_time", "time" } }) do
			local option = display.options[i]

			t.eq(option.text, expected[1])
			t.eq(option.value, expected[2])
			t.eq(option.icon, mod.textures.warpfire)
			t.same(option.icon_colour, default_colour, option.value .. ": the default colour")
		end

		t.same(mod.colors.warpfire, default_colour, "the default is option three")
		t.eq(colour.setting_id, "warpfire_color_option")
		t.eq(colour.default_value, "warpfire_color_option_three")
	end },

	{ "Sanctification's texts: all 12 languages, each with its own term without the game's (UT-20)", function(t)
		local localization = load_localization(t)

		for _, key in ipairs({ "sanctification", "sanctification_display", "sanctification_color_option",
			COLOR_OPTIONS[1], COLOR_OPTIONS[2], COLOR_OPTIONS[3] }) do
			local entry = localization[key]

			t.ok(entry, "no text " .. key)

			for _, lang in ipairs(LANGUAGES) do
				t.ok(type(entry[lang]) == "string" and entry[lang] ~= "", key .. " has no " .. lang .. " text")
			end
		end

		for key, texts in pairs(TITLES) do
			for _, lang in ipairs(LANGUAGES) do
				t.eq(localization[key][lang], texts[lang], key .. " " .. lang)
			end
		end

		-- No saved language_id: the game's term is not asked for, and DMF shows the English text.
		local answered, env = load_localization(t, { localize = { [TERM_KEY] = "Weihe" } })

		for key, texts in pairs(TITLES) do
			for _, lang in ipairs(LANGUAGES) do
				t.eq(answered[key][lang], texts[lang], "language_id unset: " .. key .. " " .. lang)
			end
		end

		t.eq(env.mod:localize("sanctification"), "Show Sanctification")
	end },

	{ "Sanctification's texts: the game's term in the saved language's entry only (UT-20)", function(t)
		for _, language in ipairs(LANGUAGES) do
			local localization, env = load_localization(t, { language = language, localize = { [TERM_KEY] = "TERM" } })

			for key, texts in pairs(TITLES) do
				for _, lang in ipairs(LANGUAGES) do
					local expected = lang == language and with_term(texts[lang], lang, "TERM") or texts[lang]

					t.eq(localization[key][lang], expected, language .. ": " .. key .. " " .. lang)
				end
			end

			t.eq(env.mod:localize("sanctification_display"),
				with_term(TITLES.sanctification_display[language], language, "TERM"), language .. ": what DMF shows")
		end

		-- A language_id Healthbars has no texts for: DMF shows English, with its own term.
		local localization, env = load_localization(t, { language = "xx", localize = { [TERM_KEY] = "TERM" } })

		t.eq(localization.sanctification.en, "Show Sanctification")
		t.eq(env.mod:localize("sanctification"), "Show Sanctification")
	end },

	{ "Sanctification's texts: no term from the game, an empty one or none at all give each its own (UT-20)", function(t)
		-- Unknown to the game (the stand-in's "<unlocalized ...>"), before the localization manager is
		-- ready (""), and answers that are not text.
		for _, answer in ipairs({ false, "", "<unlocalized \"" .. TERM_KEY .. "\": string not found>", 5, {} }) do
			local localize = {}

			if answer ~= false then
				localize[TERM_KEY] = answer
			end

			for _, language in ipairs({ "en", "de", "ja" }) do
				local localization = load_localization(t, { language = language, localize = localize })

				for key, texts in pairs(TITLES) do
					for _, lang in ipairs(LANGUAGES) do
						t.eq(localization[key][lang], texts[lang],
							tostring(answer) .. ", " .. language .. ": " .. key .. " " .. lang)
					end
				end
			end
		end
	end },

	{ "Sanctification's texts: a term with a % survives DMF's string.format of every title (UT-20)", function(t)
		for _, language in ipairs(LANGUAGES) do
			local localization = load_localization(t, { language = language, localize = { [TERM_KEY] = "100% Holy" } })

			for key, texts in pairs(TITLES) do
				for _, lang in ipairs(LANGUAGES) do
					local ok, text = pcall(string.format, localization[key][lang])

					t.ok(ok, language .. ": " .. key .. " " .. lang .. ": " .. tostring(text))

					if lang == language then
						t.eq(text, with_term(texts[lang], lang, "100% Holy"), key .. " " .. lang)
					else
						t.eq(text, texts[lang], key .. " " .. lang)
					end
				end
			end
		end
	end },

	{ "Warpfire display's text: all 12 languages as written, each with its colour dropdown's word for warpfire, in its own script, no % (UT-20)",
		function(t)
		local localization = load_localization(t)
		local entry = localization.warpfire_display
		local TEXTS = {
			en = "Warpfire display", de = "Warpfeueranzeige", it = "Visualizzazione del fuoco Warp",
			es = "Visualización del fuego disforme", pl = "Wyświetlanie spaczonego ognia",
			["pt-br"] = "Exibição do fogo disforme", ja = "ワープファイア表示", ko = "워프파이어 표시",
			["zh-cn"] = "亚空间火焰显示", ["zh-tw"] = "亞空間火焰顯示", ru = "Отображение варп-огня",
			fr = "Affichage du feu du Warp",
		}
		-- Each language's word for warpfire in warpfire_color_option, so the two sub-widgets agree.
		local WORDS = {
			en = "warpfire", de = "warpfeuer", it = "fuoco warp", es = "fuego disforme", pl = "spaczonego ognia",
			["pt-br"] = "fogo disforme", ja = "ワープファイア", ko = "워프파이어", ["zh-cn"] = "亚空间火焰",
			["zh-tw"] = "亞空間火焰", ru = "варп-огня", fr = "feu du warp",
		}
		-- The scripts a language's letters may come from.
		local LATIN = { latin = true }
		local SCRIPTS = { en = LATIN, de = LATIN, it = LATIN, es = LATIN, pl = LATIN, ["pt-br"] = LATIN, fr = LATIN,
			ru = { cyrillic = true }, ja = { kana = true, han = true }, ko = { hangul = true }, ["zh-cn"] = { han = true },
			["zh-tw"] = { han = true } }

		-- The script of a UTF-8 character's code point; nil for spaces and punctuation.
		local function script_of(char)
			local b1, b2, b3 = char:byte(1, 3)
			local cp = #char == 1 and b1 or #char == 2 and (b1 % 32) * 64 + b2 % 64 or
				(b1 % 16) * 4096 + (b2 % 64) * 64 + b3 % 64

			if char:match("^%a$") or cp >= 0xC0 and cp < 0x250 then
				return "latin"
			elseif cp >= 0x400 and cp < 0x530 then
				return "cyrillic"
			elseif cp >= 0x3040 and cp < 0x3100 then
				return "kana"
			elseif cp >= 0x4E00 and cp < 0xA000 then
				return "han"
			elseif cp >= 0xAC00 and cp < 0xD7A4 then
				return "hangul"
			elseif #char == 1 and char:match("^[%s%-]$") then
				return nil
			end

			return "other"
		end

		t.ok(entry, "no text warpfire_display")

		for _, lang in ipairs(LANGUAGES) do
			local text = entry[lang]

			t.eq(text, TEXTS[lang], lang)
			t.ok(not text:find("%", 1, true), lang .. ": a %")
			t.ok(text:lower():find(WORDS[lang], 1, true), lang .. ": the word for warpfire")
			t.ok(localization.warpfire_color_option[lang]:lower():find(WORDS[lang], 1, true),
				lang .. ": the colour dropdown's word")

			for char in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
				local script = script_of(char)

				t.ok(script == nil or SCRIPTS[lang][script], lang .. ": " .. char .. " is " .. tostring(script))
			end

			local ok, formatted = pcall(string.format, text)

			t.ok(ok and formatted == text, lang .. ": DMF's string.format")
		end
	end },

	{ "the estimates' ~: a checkbox after DOT numbers only and before the warning's switch in the page's General group, on by default, its title and tooltip in all 12 languages with each one's Time (s) and word for estimated (UT-03, UT-20)",
		function(t)
		local Settings, data = load(t)
		local localization = load_localization(t)
		local checkbox, group = widget_of(Settings, data, "show_time_estimate_symbol")
		local siblings, at = group.sub_widgets, nil

		for i = 1, #siblings do
			if siblings[i] == checkbox then
				at = i
			end
		end

		t.eq(group.tab, localization.tab_dot_debuffs.en)
		t.eq(siblings[at - 1].setting_id, "dot_numbers_only")
		t.eq(siblings[at + 1].setting_id, "expiry_warning")
		t.eq(group.setting_id, "dot_debuff_general_settings")
		t.eq(checkbox.type, "checkbox")
		t.eq(checkbox.default_value, true)
		t.eq(checkbox.tooltip, "show_time_estimate_symbol_tooltip")
		t.eq(checkbox.sub_widgets, nil)

		local titles, tooltips = localization.show_time_estimate_symbol, localization[checkbox.tooltip]
		local TITLES_AS_WRITTEN = {
			en = "Show ~ before estimated times", de = "~ vor geschätzten Zeiten anzeigen",
			it = "Mostra ~ prima dei tempi stimati", es = "Mostrar ~ antes de los tiempos estimados",
			pl = "Pokaż ~ przed szacowanym czasem", ["pt-br"] = "Exibir ~ antes de tempos estimados",
			ja = "推定時間の前に ~ を表示", ko = "추정 시간 앞에 ~ 표시", ["zh-cn"] = "在估算时间前显示 ~",
			["zh-tw"] = "在估算時間前顯示 ~", ru = "Показывать ~ перед приблизительным временем",
			fr = "Afficher ~ devant les temps estimés",
		}
		-- The word for estimated, as Stagger's tooltip has it.
		local WORDS = {
			en = "estimate", de = "geschätzt", it = "stima", es = "estima", pl = "szacowan", ["pt-br"] = "estima",
			ja = "推定", ko = "추정", ["zh-cn"] = "估算", ["zh-tw"] = "估算", ru = "приблизительн", fr = "estim",
		}

		for _, lang in ipairs(LANGUAGES) do
			t.eq(titles[lang], TITLES_AS_WRITTEN[lang], lang)
			t.ok(localization.stagger_tooltip[lang]:find(WORDS[lang], 1, true), lang .. ": Stagger's word for estimated")
			t.ok(tooltips[lang]:find(localization.display_time[lang], 1, true), lang .. ": the option's name")
			t.ok(tooltips[lang]:find("Fatshark", 1, true), lang .. ": whose servers")

			for key, text in pairs({ title = titles[lang], tooltip = tooltips[lang] }) do
				local where = lang .. ", " .. key
				local ok, formatted = pcall(string.format, text)

				t.ok(text:find("~", 1, true), where .. ": the symbol")
				t.ok(text:find(WORDS[lang], 1, true), where .. ": the word for estimated")
				t.ok(ok and formatted == text, where .. ": DMF's string.format")
			end
		end

		-- Taiwan's own characters and words, not the mainland's.
		for _, word in ipairs({ "时", "间", "显", "务", "标", "关", "闭", "项", "后", "数", "仅", "服务器", "服務器" }) do
			t.eq((titles["zh-tw"] .. tooltips["zh-tw"]):find(word, 1, true), nil, "zh-tw: " .. word)
		end
	end },

	{ "Warn before effects end: a checkbox, on by default, the last of the page's General group, and under it a slider of 2 to 4 seconds in steps of 0.1, 2 by default (UT-03, #160)",
		function(t)
		local Settings, data = load(t)
		local localization = load_localization(t)
		local checkbox, group = widget_of(Settings, data, "expiry_warning")
		local slider, parent = widget_of(Settings, data, "expiry_warning_seconds")

		t.eq(group.tab, localization.tab_dot_debuffs.en)
		t.eq(group.setting_id, "dot_debuff_general_settings")
		t.ok(group.sub_widgets[#group.sub_widgets] == checkbox, "the last of its group")
		t.ok(parent == checkbox, "the slider is under the switch")
		t.same(checkbox, { setting_id = "expiry_warning", type = "checkbox", default_value = true,
			tooltip = "expiry_warning_tooltip", sub_widgets = { slider } })
		t.same(slider, { setting_id = "expiry_warning_seconds", type = "numeric", default_value = 2, range = { 2, 4 },
			decimals_number = 1, step_size_value = 0.1, tooltip = "expiry_warning_seconds_tooltip" })

		-- Every effect that can warn lasts longer than the slider's highest value, so none warns from its start on.
		local Engine = dofile(t.root .. "tests/Healthbars/support/status_engine.lua")
		local templates = dofile(t.root .. "tests/Healthbars/fixtures/buff_templates.lua").templates
		local sources = 0

		for _, entry in ipairs(Engine.new(t).Status.REGISTRY) do
			for _, source in ipairs(entry.warn and entry.sources or {}) do
				local duration = templates[source[1]].duration

				t.ok(duration == nil or duration > slider.range[2], source[1])
				sources = sources + 1
			end
		end

		t.eq(sources, 13, "the sources of the five effects")
	end },

	{ "Warn before effects end: the titles and tooltips of the switch and its slider in all 12 languages, no %, each effect that can warn named in the tooltip as in its display setting's title (UT-20, #160)",
		function(t)
		local localization = load_localization(t)
		local TITLES_AS_WRITTEN = {
			expiry_warning = {
				en = "Warn before effects end", de = "Vor dem Ende von Effekten warnen",
				it = "Avvisa prima della fine degli effetti", es = "Avisar antes de que terminen los efectos",
				pl = "Ostrzegaj przed końcem efektów", ["pt-br"] = "Avisar antes do fim dos efeitos",
				ja = "効果が切れる前に知らせる", ko = "효과가 끝나기 전에 알림", ["zh-cn"] = "效果结束前提醒",
				["zh-tw"] = "效果結束前提醒", ru = "Предупреждать перед окончанием эффектов", fr = "Avertir avant la fin des effets",
			},
			expiry_warning_seconds = {
				en = "Seconds before the end", de = "Sekunden vor dem Ende", it = "Secondi prima della fine",
				es = "Segundos antes del final", pl = "Sekundy przed końcem", ["pt-br"] = "Segundos antes do fim",
				ja = "終了までの秒数", ko = "끝나기 전 시간(초)", ["zh-cn"] = "提前秒数", ["zh-tw"] = "提前秒數",
				ru = "Секунд до окончания", fr = "Secondes avant la fin",
			},
		}
		-- The names that stay English in most languages.
		local SKULL, THUNDER, SHOCK = "skullcrusher", "thunderstrike", "empyric shock"
		-- Each effect's name, as both its display setting's title and the tooltip have it (the case and the
		-- hyphens of German compounds aside).
		local NAMES = {
			en = { "brittleness", SKULL, THUNDER, SHOCK, "phosphor burn" },
			de = { "sprödigkeit", SKULL, THUNDER, SHOCK, "phosphorbrand" },
			it = { "fragilità", SKULL, THUNDER, SHOCK, "bruciatura al fosforo" },
			es = { "fragilidad", SKULL, THUNDER, SHOCK, "quemadura de fósforo" },
			pl = { "kruchości", SKULL, THUNDER, SHOCK, "podpalenia fosforowego" },
			["pt-br"] = { "fragilidade", SKULL, THUNDER, SHOCK, "queimadura de fósforo" },
			ja = { "脆弱性", "スカルクラッシャー", "サンダーストライク", "エンピリック・ショック", "燐光炎上" },
			ko = { "취약성", "스컬크러셔", "썬더스트라이크", "엠피릭 쇼크", "인 화상" },
			["zh-cn"] = { "脆弱", "碎颅者", "雷击", "亚空间震击", "磷火燃烧" },
			["zh-tw"] = { "脆弱", "碎顱者", "雷擊", "亞空間震波", "磷火燃燒" },
			ru = { "хрупкости", SKULL, THUNDER, SHOCK, "фосфорного горения" },
			fr = { "fragilité", SKULL, THUNDER, SHOCK, "brûlure au phosphore" },
		}
		local ORDER = { "brittleness", "skullcrusher", "thunderstrike", "empyric_shock", "phosphor_burn" }
		local Engine = dofile(t.root .. "tests/Healthbars/support/status_engine.lua")
		local displays, warning = {}, 0

		-- The effects of the status engine's registry that can warn are the ones above.
		for _, entry in ipairs(Engine.new(t).Status.REGISTRY) do
			if entry.warn then
				displays[entry.id] = entry.mode[1]
				warning = warning + 1
			end
		end

		t.eq(warning, #ORDER, "effects that can warn")

		local function plain(text)
			return (text:lower():gsub("%-", " "))
		end

		for _, lang in ipairs(LANGUAGES) do
			for key, titles in pairs(TITLES_AS_WRITTEN) do
				local title, tooltip = localization[key][lang], localization[key .. "_tooltip"][lang]

				t.eq(title, titles[lang], key .. " " .. lang)
				t.ok(type(tooltip) == "string" and #tooltip > #title, key .. " " .. lang .. ": the tooltip")
				t.eq((title .. tooltip):find("%", 1, true), nil, key .. " " .. lang .. ": a %")

				for other = 1, #LANGUAGES do
					t.ok(LANGUAGES[other] == lang or localization[key .. "_tooltip"][LANGUAGES[other]] ~= tooltip,
						key .. ": the same tooltip in " .. lang .. " and " .. LANGUAGES[other])
				end
			end

			local tooltip = plain(localization.expiry_warning_tooltip[lang])

			for k, id in ipairs(ORDER) do
				local name = NAMES[lang][k]

				t.ok(displays[id], id .. " can warn")
				t.ok(tooltip:find(name, 1, true), lang .. ": the tooltip names " .. name)
				t.ok(plain(localization[displays[id]][lang]):find(name, 1, true), lang .. ": " .. displays[id] .. " has " ..
					name)
			end

			-- How long most of them last (the buff templates' 5 s), in the slider's tooltip.
			t.ok(localization.expiry_warning_seconds_tooltip[lang]:find("5", 1, true), lang .. ": the 5 seconds")
		end

		-- Taiwan's own characters, not the mainland's.
		for _, word in ipairs({ "时", "图", "标", "会", "让", "适", "显", "条", "领", "续", "伤", "层", "减", "数", "较", "击",
			"结", "没", "动", "闪", "亚", "颅", "烧", "间", "从", "随", "几" }) do
			for key in pairs(TITLES_AS_WRITTEN) do
				t.eq((localization[key]["zh-tw"] .. localization[key .. "_tooltip"]["zh-tw"]):find(word, 1, true), nil,
					"zh-tw, " .. key .. ": " .. word)
			end
		end
	end },

	{ "the healthbars' width: a slider under Show health bar, 50 to 150 % in steps of 5, its title and tooltip in all 12 languages with each one's words (UT-03, UT-20)",
		function(t)
		local Settings, data = load(t)
		local localization = load_localization(t)
		local slider, parent = widget_of(Settings, data, "healthbar_width_scale")

		t.eq(parent.setting_id, "show_bar")
		t.eq(#parent.sub_widgets, 1)
		t.eq(parent.type, "checkbox")
		t.eq(parent.default_value, true)
		t.same(slider, { setting_id = "healthbar_width_scale", type = "numeric", default_value = 100, range = { 50, 150 },
			step_size_value = 5, tooltip = "healthbar_width_scale_tooltip" })
		-- The slider's steps reach the default.
		t.eq((slider.default_value - slider.range[1]) % slider.step_size_value, 0)

		local titles, tooltips = localization.healthbar_width_scale, localization[slider.tooltip]
		local TITLES_SHOWN = {
			en = "Healthbar width (%)", de = "Breite der Lebensbalken (%)", it = "Larghezza delle barre della salute (%)",
			es = "Anchura de las barras de salud (%)", pl = "Szerokość pasków zdrowia (%)",
			["pt-br"] = "Largura das barras de vida (%)", ja = "体力バーの幅（%）", ko = "체력 표시줄 너비(%)",
			["zh-cn"] = "血条宽度（%）", ["zh-tw"] = "血條寬度（%）", ru = "Ширина полосок здоровья (%)",
			fr = "Largeur des barres de santé (%)",
		}
		-- The words both texts share: the width's, the healthbar's as Show health bar's title has it (its stem
		-- where the case or number differs), and in the tooltip the boss bar's as its setting's title.
		local WIDTHS = { en = "width", de = "breite", it = "larghezza", es = "anchura", pl = "szerokość",
			["pt-br"] = "largura", ja = "幅", ko = "너비", ["zh-cn"] = "宽度", ["zh-tw"] = "寬度", ru = "ширин",
			fr = "largeur" }
		local BARS = { en = "bar", de = "Lebensbalken", it = "della salute", es = "de salud", pl = "zdrowia",
			["pt-br"] = "de vida", ja = "体力バー", ko = "체력 표시줄", ["zh-cn"] = "血条", ["zh-tw"] = "血條",
			ru = "здоровья", fr = "de santé" }
		local BOSS = { en = "oss health bars", de = "osslebensbalken", it = "boss", es = "jefes", pl = "bossów",
			["pt-br"] = "chefes", ja = "ボス体力バー", ko = "보스 체력 표시줄", ["zh-cn"] = "首领生命条", ["zh-tw"] = "首領血條",
			ru = "здоровья боссов", fr = "boss" }

		-- Cyrillic capitals of the words above, which lower() leaves as they are.
		local function lower(text)
			return (text:lower():gsub("Ш", "ш"):gsub("П", "п"))
		end

		for _, lang in ipairs(LANGUAGES) do
			local ok, title = pcall(string.format, titles[lang])

			t.ok(ok, lang .. ": the title through DMF's string.format")
			t.eq(title, TITLES_SHOWN[lang], lang)
			t.eq(tooltips[lang]:find("%", 1, true), nil, lang .. ": no % in the tooltip")
			t.ok(localization.show_bar[lang]:find(BARS[lang], 1, true), lang .. ": Show health bar's word")
			t.ok(localization.show_vanilla_boss_bar_indicators[lang]:find(BOSS[lang], 1, true), lang .. ": the boss bars' word")
			t.ok(tooltips[lang]:find(BOSS[lang], 1, true), lang .. ": the boss bars in the tooltip")

			for key, text in pairs({ title = title, tooltip = tooltips[lang] }) do
				t.ok(lower(text):find(WIDTHS[lang], 1, true), lang .. ", " .. key .. ": the word for width")
				t.ok(text:find(BARS[lang], 1, true), lang .. ", " .. key .. ": the word for healthbar")
			end
		end

		-- Taiwan's own characters, not the mainland's.
		for _, word in ipairs({ "条", "宽", "变", "敌", "数", "标", "签", "记", "维", "较", "时", "会", "顶", "响", "屏幕" }) do
			t.eq((titles["zh-tw"] .. tooltips["zh-tw"]):find(word, 1, true), nil, "zh-tw: " .. word)
		end
	end },

	{ "Fade healthbars behind other enemies: a checkbox, off by default, after Show health bar, and under it a slider of 0 to 90 % in steps of 5, 40 by default; titles and tooltips in all 12 languages with each one's words (UT-03, UT-20, #192)",
		function(t)
		local Settings, data = load(t)
		local localization = load_localization(t)
		local switch, group = widget_of(Settings, data, "fade_covered_healthbars")
		local slider = { setting_id = "covered_healthbar_opacity", type = "numeric", default_value = 40, range = { 0, 90 },
			step_size_value = 5, tooltip = "covered_healthbar_opacity_tooltip" }

		t.eq(group.setting_id, "feature_toggles")
		t.same(switch, { setting_id = "fade_covered_healthbars", type = "checkbox", default_value = false,
			tooltip = "fade_covered_healthbars_tooltip", sub_widgets = { slider } })
		t.eq((slider.default_value - slider.range[1]) % slider.step_size_value, 0, "the slider's steps reach the default")

		for i, widget in ipairs(group.sub_widgets) do
			if widget == switch then
				t.eq(group.sub_widgets[i - 1].setting_id, "show_bar")
			end
		end

		-- The healthbar's word as Show health bar's title has it, the boss bars' as their setting's title, and a word for
		-- the info label and for the captains, as in the tests of the width.
		local BARS = { en = "health bar", de = "Lebensbalken", it = "della salute", es = "de salud", pl = "zdrowia",
			["pt-br"] = "de vida", ja = "体力バー", ko = "체력 표시줄", ["zh-cn"] = "血条", ["zh-tw"] = "血條",
			ru = "здоровья", fr = "de santé" }
		local BOSS = { en = "oss health bars", de = "osslebensbalken", it = "boss", es = "jefes", pl = "bossów",
			["pt-br"] = "chefes", ja = "ボス体力バー", ko = "보스 체력 표시줄", ["zh-cn"] = "首领生命条", ["zh-tw"] = "首領血條",
			ru = "здоровья боссов", fr = "boss" }
		local seen = {}

		for _, lang in ipairs(LANGUAGES) do
			-- DMF puts titles and named tooltips through string.format.
			local function shown(key)
				local text = localization[key][lang]

				t.ok(type(text) == "string" and text ~= "", lang .. ": " .. key)

				local ok, formatted = pcall(string.format, text)

				t.ok(ok, lang .. ": " .. key .. " through DMF's string.format")
				t.eq(formatted:find("\226\128\148", 1, true), nil, lang .. ": no em dash in " .. key)
				t.eq(formatted:find("  ", 1, true), nil, lang .. ": no double space in " .. key)

				return formatted
			end

			local title, tooltip = shown("fade_covered_healthbars"), shown(switch.tooltip)
			local opacity, opacity_tooltip = shown(slider.setting_id), shown(slider.tooltip)

			t.eq(title:find("%", 1, true), nil, lang .. ": no % in the title")
			t.eq(tooltip:find("%", 1, true), nil, lang .. ": no % in the tooltip")
			t.eq(opacity_tooltip:find("%", 1, true), nil, lang .. ": no % in the slider's tooltip")
			t.ok(opacity:find("%)", 1, true) or opacity:find("%）", 1, true), lang .. ": one % in the slider's title: " .. opacity)
			t.eq(select(2, opacity:gsub("%%", "")), 1, lang .. ": one % in the slider's title")

			t.ok(tooltip:gsub("ealthbars", "ealth bars"):find(BARS[lang], 1, true), lang .. ": the healthbar's word")
			t.ok(localization.show_bar[lang]:lower():find(BARS[lang]:lower(), 1, true), lang .. ": as in Show health bar")
			t.ok(tooltip:find(BOSS[lang], 1, true), lang .. ": the boss bars'")
			t.ok(tooltip:find("3", 1, true), lang .. ": the 3 seconds")
			t.ok(opacity_tooltip:find("0", 1, true), lang .. ": what 0 does")

			for _, text in ipairs({ title, tooltip, opacity_tooltip }) do
				t.eq(seen[text], nil, lang .. ": a text of its own")
				seen[text] = true
			end
		end

		-- Taiwan's own characters, not the mainland's.
		for _, word in ipairs({ "条", "后", "敌", "挡", "数", "标", "签", "记", "让", "会", "内", "怪物", "连", "队", "顶", "领", "响",
			"屏幕", "设", "时", "杂", "乱", "击" }) do
			for _, key in ipairs({ "fade_covered_healthbars", "fade_covered_healthbars_tooltip", "covered_healthbar_opacity",
				"covered_healthbar_opacity_tooltip" }) do
				t.eq(localization[key]["zh-tw"]:find(word, 1, true), nil, "zh-tw, " .. key .. ": " .. word)
			end
		end
	end },

	{ "the DoT and debuff page: General, DoTs and Debuffs, each indicator in the group of its kind and in the page's order as before, titles in all 12 languages (UT-03, UT-20)",
		function(t)
		local Settings, data = load(t)
		local localization = load_localization(t)
		local page = widget_of(Settings, data, "dot_debuff_settings")
		local groups = {}

		for i, group in ipairs(page.sub_widgets) do
			local ids = {}

			for k, widget in ipairs(group.sub_widgets) do
				ids[k] = widget.setting_id
			end

			t.eq(group.type, "group")
			t.eq(group.tab, page.tab, "the page's tab, for Alf's extension")
			groups[i] = { group.setting_id, group.title or false, ids }
		end

		t.same(groups, {
			{ "dot_debuff_general_settings", "tab_general",
				{ "dot_text_font_size", "debuff_text_font_size", "outlined_numbers", "dot_numbers_only",
					"show_time_estimate_symbol", "expiry_warning" } },
			{ "dot_settings", false,
				{ "bleed", "chordclaw_bleed", "burn", "phosphor_burn", "sanctification", "warpfire", "toxin" } },
			{ "debuff_settings", false, { "brittleness_indicator", "electrocuted", "weapon_malfunction", "stagger",
				"skullcrusher", "thunderstrike", "melee_damage_taken", "damage_taken", "empyric_shock" } },
		})

		-- The status engine's split: each indicator is in the group of its kind.
		local Engine = dofile(t.root .. "tests/Healthbars/support/status_engine.lua")
		local Status = Engine.new(t).Status
		local dots = {}

		for _, id in ipairs(groups[2][3]) do
			dots[id] = true
		end

		for i = 1, Status.COUNT do
			local id = Status.IDS[i]

			t.eq(Status.IS_DOT[i] == true, dots[id == "brittleness" and "brittleness_indicator" or id] == true, id)
		end

		-- The two titles are the halves of the page's own.
		for _, lang in ipairs(LANGUAGES) do
			local whole = localization.dot_debuff_settings[lang]:lower()
			local dot, debuff = localization.dot_settings[lang], localization.debuff_settings[lang]

			t.ok(dot and debuff, lang)
			t.eq(dot:find("%", 1, true) or debuff:find("%", 1, true), nil, lang .. ": a %")

			-- The page has the short form of DoTs in English and German; lower() leaves other scripts as they are.
			if lang == "ru" then
				t.ok(whole:find("слабления", 1, true) and debuff == "Ослабления" and whole:find(dot:lower(), 1, true), lang)
			elseif lang == "pl" then
				t.ok(whole:find("osłabienia", 1, true) and debuff == "Osłabienia" and whole:find("w czasie", 1, true), lang)
			else
				t.ok(whole:find((dot:lower():gsub("^dots$", "dot")), 1, true), lang .. ": " .. dot)
				t.ok(whole:find(debuff:lower(), 1, true), lang .. ": " .. debuff)
			end
		end
	end },

	{ "Outlined numbers: Off by default, Soft shadow and Full edge, their texts in all 12 languages, and what each has the drawing do (UT-03, UT-20, #158)",
		function(t)
		local Settings, data = load(t)
		local localization = load_localization(t)
		local widget = widget_of(Settings, data, "outlined_numbers")

		t.same({ widget.type, widget.default_value, widget.tooltip, widget.title or false },
			{ "dropdown", "off", "outlined_numbers_tooltip", false })
		t.same(widget.options, { { text = "display_outline_off", value = "off" },
			{ text = "display_outline_soft_shadow", value = "soft_shadow" },
			{ text = "display_outline_full_edge", value = "full_edge" } })

		for _, lang in ipairs(LANGUAGES) do
			local tooltip = localization.outlined_numbers_tooltip[lang]
			local soft, full = localization.display_outline_soft_shadow[lang], localization.display_outline_full_edge[lang]

			t.ok(tooltip:find(soft, 1, true), lang .. ": the tooltip names " .. soft)
			t.ok(tooltip:find(full, 1, true), lang .. ": the tooltip names " .. full)
			t.ok(soft ~= full and localization.display_outline_off[lang] ~= full, lang)

			for _, key in ipairs({ "outlined_numbers", "outlined_numbers_tooltip", "display_outline_off",
				"display_outline_soft_shadow", "display_outline_full_edge" }) do
				t.eq(localization[key][lang]:find("%", 1, true), nil, lang .. ", " .. key .. ": a %")
			end
		end

		for _, word in ipairs({ "数", "阴", "边", "关", "对", "图", "标", "战", "斗", "显", "响" }) do
			for _, key in ipairs({ "outlined_numbers", "outlined_numbers_tooltip", "display_outline_off",
				"display_outline_soft_shadow", "display_outline_full_edge" }) do
				t.eq(localization[key]["zh-tw"]:find(word, 1, true), nil, "zh-tw, " .. key .. ": " .. word)
			end
		end

		-- The core hands the value to the drawing with the next refresh, and an unknown one as off.
		local settings = {}
		local env = t.Env.new({ settings = settings })

		env.mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")

		local core = env:load(MOD_DIR .. "HealthbarsCore.lua")
		local _, Layout = core.get_status()

		for _, case in ipairs({ { nil, 0 }, { "soft_shadow", 1 }, { "full_edge", 2 }, { "off", 0 }, { "full_edge", 2 },
			{ "something", 0 }, { true, 0 } }) do
			settings.outlined_numbers = case[1]
			core.on_settings_changed()
			core.refresh_boss_status()
			t.eq(Layout.OUTLINE, case[2], tostring(case[1]))
		end
	end },

	{ "an enemy's switches of a feature that is off under General are hidden on the options page, and back when it is on (UT-03)",
		function(t)
		-- What DMF makes of the options for its page, and how it hides what is under a switch that is off
		-- (dmf/scripts/mods/dmf/modules/core/options.lua, unfold_table;
		-- dmf/scripts/mods/dmf/modules/ui/options/mod_options.lua, update_widget_set_visibility): written anew
		-- for the test, for checkboxes and groups, the parents Healthbars has.
		local function page_of(widgets, get)
			local flat, templates = { { type = "header", index = 1 } }, {}

			local function add(list, parent_index)
				for _, widget in ipairs(list) do
					local index = #flat + 1

					flat[index] = { index = index, parent_index = parent_index, type = widget.type, setting_id = widget.setting_id }
					templates[index] = { setting_id = widget.setting_id,
						controls_sub_widgets = widget.type == "checkbox" and widget.sub_widgets and true or nil }

					if widget.sub_widgets then
						add(widget.sub_widgets, index)
					end
				end
			end

			add(widgets, 1)

			local calls = 0
			local dmf = {}

			function dmf.update_mod_options_visibility(self, options_templates, mod_name)
				calls = calls + 1
				assert(self == dmf and options_templates.dynamic_widget_sets.Healthbars.widgets == flat)

				local visible, changed = { true }, false

				for i = 2, #flat do
					local parent = flat[flat[i].parent_index]

					visible[i] = visible[parent.index] and (parent.type ~= "checkbox" or get(parent.setting_id) == true)

					local hidden = not visible[i]

					if templates[i].hidden ~= hidden then
						templates[i].hidden = hidden
						changed = true
					end
				end

				return changed
			end

			return dmf, { dynamic_widget_sets = { Healthbars = { widgets = flat, templates = templates } } }, function()
				local out = {}

				for i = 2, #flat do
					if templates[i].hidden and flat[i].type ~= "group" then
						out[#out + 1] = flat[i].setting_id
					end
				end

				table.sort(out)

				return out
			end, function(id)
				for i = 2, #flat do
					if flat[i].setting_id == id then
						return templates[i]
					end
				end
			end, function()
				return calls
			end
		end

		local Settings, data = load(t)
		local settings, breeds = {}, {}

		for _, entry in ipairs(Settings.describe(data)) do
			settings[entry.id] = entry.default

			local breed = entry.id:match("^(.*)_info_label_content$")

			if breed then
				breeds[#breeds + 1] = breed
			end
		end

		-- The first enemy is off as a whole: DMF hides what is under its switch.
		t.ok(#breeds >= 3, #breeds .. " enemies")
		table.sort(breeds)

		for i, breed in ipairs(breeds) do
			settings[breed .. "_enabled"] = i > 1
			-- The second has a width of its own, so DMF shows its slider.
			settings[breed .. "_own_healthbar_width"] = i == 2
		end

		local env = t.Env.new({ settings = settings })
		local dmf, options_templates, hidden, template_of, calls = page_of(data.options.widgets, function(id)
			return settings[id]
		end)

		env.mods.DMF = dmf
		env.mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")
		env:load(MOD_DIR .. "Healthbars.lua")

		local handler

		for _, call in ipairs(env:calls_of("hook")) do
			if call.args[1] == dmf then
				t.eq(call.args[2], "update_mod_options_visibility")
				t.eq(handler, nil, "one hook")
				handler = call.args[3]
			end
		end

		t.ok(handler, "the page's visibility is hooked")

		local original = dmf.update_mod_options_visibility

		local function update(mod_name)
			return handler(original, dmf, options_templates, mod_name)
		end

		-- What DMF hides by itself with these settings.
		original(dmf, options_templates)

		local by_dmf = hidden()

		t.eq(update(), false, "everything on under General: nothing more")
		t.same(hidden(), by_dmf)

		-- The opacity of healthbars behind other enemies goes with its switch, which is off by default (#192).
		local function opacity_hidden()
			return (" " .. table.concat(hidden(), " ") .. " "):find(" covered_healthbar_opacity ", 1, true) ~= nil
		end

		t.eq(opacity_hidden(), true)
		settings.fade_covered_healthbars = true
		t.eq(update(), true)
		t.eq(opacity_hidden(), false)
		t.eq(#hidden(), #by_dmf - 1, "and nothing else")
		settings.fade_covered_healthbars = false
		t.eq(update(), true)
		t.same(hidden(), by_dmf)

		-- The features and what each hides on every enemy that is on.
		local FEATURES = {
			{ "show_bar", { "_show_healthbar", "_own_healthbar_width", "_healthbar_width" }, { "healthbar_width_scale" } },
			{ "show_damage_numbers", { "_show_damage_numbers" }, { "damage_number_animation", "damage_number_limit",
				"damage_number_normal_size", "damage_number_normal_color", "damage_number_critical_size",
				"damage_number_critical_color", "damage_number_weakspot_size", "damage_number_weakspot_color" } },
			{ "show_dps", { "_show_dps" }, { "dps_report_duration", "dps_report_size", "dps_report_color" } },
			{ "show_armour_type", { "_show_info_label", "_info_label_content" }, { "info_label_size", "info_label_color" } },
		}

		local function expect(off)
			local set, out = {}, {}

			for _, id in ipairs(by_dmf) do
				set[id] = true
			end

			for _, feature in ipairs(off) do
				for i = 2, #breeds do
					for _, suffix in ipairs(feature[2]) do
						set[breeds[i] .. suffix] = true
					end
				end

				for _, id in ipairs(feature[3]) do
					set[id] = true
				end
			end

			for id in pairs(set) do
				out[#out + 1] = id
			end

			table.sort(out)

			return out
		end

		for _, feature in ipairs(FEATURES) do
			local id = feature[1]

			-- The page asks again only for a switch marked as one with settings below it.
			t.eq(template_of(id).controls_sub_widgets, true, id)
			t.eq(template_of(id).mod_name, "Healthbars", id)
			settings[id] = false
			t.eq(update("Healthbars"), true, id .. " off: the page changes")
			t.same(hidden(), expect({ feature }), id .. " off")
			settings[id] = true
			t.eq(update("Healthbars"), true, id .. " on: the page changes")
			t.same(hidden(), by_dmf, id .. " on again")
		end

		for _, feature in ipairs(FEATURES) do
			settings[feature[1]] = false
		end

		update("Healthbars")
		t.same(hidden(), expect(FEATURES), "all four off")

		-- The DoTs' and debuffs' switches of an enemy stay.
		for i = 2, #breeds do
			for _, suffix in ipairs({ "_enabled", "_show_dots", "_show_debuffs" }) do
				t.eq(template_of(breeds[i] .. suffix).hidden, false, breeds[i] .. suffix)
			end
		end

		-- Every enemy's heading and its switch stay, also of the one that is off.
		for i = 1, #breeds do
			t.eq(template_of(breeds[i] .. "_settings").hidden, false, breeds[i] .. ": the heading")
			t.eq(template_of(breeds[i] .. "_enabled").hidden, false, breeds[i] .. ": its switch")
		end

		-- Another mod's page: DMF's own answer, and nothing of Healthbars is touched, also where it would
		-- have something to hide.
		original(dmf, options_templates)

		local before, dmf_alone = calls(), hidden()

		t.eq(handler(function()
			return "DMF's answer"
		end, dmf, options_templates, "AnotherMod"), "DMF's answer")
		t.eq(calls(), before)
		t.same(hidden(), dmf_alone)
		t.eq(update(), true, "every mod's page, as when it opens")
		t.same(hidden(), expect(FEATURES))

		-- A DMF whose page is made otherwise: its own answer, no error.
		for _, other in ipairs({ {}, { dynamic_widget_sets = {} }, { dynamic_widget_sets = { Healthbars = {} } } }) do
			t.eq(handler(function()
				return true
			end, dmf, other), true)
		end

		-- DMF turns a disabled mod's hooks off and keeps its page: this one goes on again.
		local function enabled_on(target)
			local n = 0

			for _, call in ipairs(env:calls_of("hook_enable")) do
				if call.args[1] == target then
					t.eq(call.args[2], "update_mod_options_visibility")
					n = n + 1
				end
			end

			return n
		end

		t.eq(enabled_on(dmf), 0)
		env.mod.on_disabled()
		t.eq(enabled_on(dmf), 1, "the hook stays on while the mod is off")

		-- And one without the function: no hook on it.
		env = t.Env.new({ settings = settings })
		env.mods.DMF = {}
		env.mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")
		env:load(MOD_DIR .. "Healthbars.lua")

		for _, call in ipairs(env:calls_of("hook")) do
			t.ok(call.args[1] ~= env.mods.DMF, "a hook on a function that is not there")
		end

		env.mod.on_disabled()
		t.eq(enabled_on(env.mods.DMF), 0)
	end },

	{ "the tooltips of the switches in the General tab and of the enemies' say where the other is, in all 12 languages (UT-20)",
		function(t)
		local Settings, data = load(t)
		local localization = load_localization(t)
		local tooltips = {}

		Settings.walk(data.options.widgets, function(widget)
			local id = widget.setting_id

			for _, suffix in ipairs({ "_show_healthbar", "_show_damage_numbers", "_show_dps", "_show_info_label" }) do
				if id:sub(-#suffix) == suffix then
					t.eq(widget.tooltip, "enemy_feature_global_setting_tooltip", id)
					tooltips[suffix] = true
				end
			end
		end)

		for _, id in ipairs({ "show_bar", "show_damage_numbers", "show_dps", "show_armour_type" }) do
			t.eq(widget_of(Settings, data, id).tooltip, "global_feature_setting_tooltip", id)
		end

		t.ok(tooltips._show_healthbar and tooltips._show_damage_numbers and tooltips._show_dps and tooltips._show_info_label)

		for _, lang in ipairs(LANGUAGES) do
			local global = localization.global_feature_setting_tooltip[lang]

			t.ok(localization.healthbar_width_scale_tooltip[lang]:find(localization.tab_enemies[lang], 1, true),
				lang .. ": the width for all names the Enemies tab")
			local enemy = localization.enemy_feature_global_setting_tooltip[lang]

			t.ok(global:find(localization.tab_enemies[lang], 1, true), lang .. ": the Enemies tab")
			t.ok(enemy:find(localization.tab_general[lang], 1, true), lang .. ": the General tab")
			t.eq((global .. enemy):find("%", 1, true), nil, lang .. ": a %")
		end
	end },

	{ "each enemy's settings stand under a heading with its name, a switch with all the others below it (UT-03, UT-20)",
		function(t)
		local Settings, data = load(t)
		local localization = load_localization(t)
		local page = widget_of(Settings, data, "enemy_settings")
		local n, seen = 0, {}

		for _, group in ipairs(page.sub_widgets) do
			t.eq(group.type, "group")
			t.ok(#group.sub_widgets > 0, group.setting_id)

			for _, heading in ipairs(group.sub_widgets) do
				local breed = heading.title

				n = n + 1
				t.eq(seen[breed], nil, breed .. " twice")
				seen[breed] = true
				t.eq(heading.setting_id, breed .. "_settings")
				t.eq(heading.type, "group")
				t.eq(heading.default_value, nil, "no value to save")
				t.eq(heading.tab, page.tab, "the page's tab, for Alf's extension")
				t.eq(#heading.sub_widgets, 1, breed)

				local switch, ids = heading.sub_widgets[1], {}

				t.same({ switch.setting_id, switch.title, switch.type }, { breed .. "_enabled", "enemy_enabled", "checkbox" })

				for i, widget in ipairs(switch.sub_widgets) do
					ids[i] = widget.setting_id
				end

				t.same(ids, { breed .. "_show_healthbar", breed .. "_show_damage_numbers", breed .. "_show_dps",
					breed .. "_show_info_label", breed .. "_show_dots", breed .. "_show_debuffs" })
			end
		end

		t.ok(n >= 7, n .. " enemies")

		for _, lang in ipairs(LANGUAGES) do
			t.eq(localization.enemy_enabled[lang]:find("%", 1, true), nil, lang .. ": a %")
		end

		-- The heading is the name alone, as the game shows it; the breed's own name where the game has none.
		local env = t.Env.new({ language = "de", localize = { loc_breed_display_name_chaos_hound = "Pockenhund",
			loc_breed_display_name_chaos_poxwalker = "" } })

		env.mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")
		t.eq(env.mod:localize("chaos_hound"), "Pockenhund")
		t.eq(env.mod:localize("chaos_poxwalker"), "chaos_poxwalker")
		t.eq(env.mod:localize("renegade_berzerker"), "renegade_berzerker")
	end },

	{ "the enemies of a group are sorted by their names, whatever the case, the accents and the order of the breeds (UT-03)",
		function(t)
		-- The names of a group, in the order the page must have; the breeds are made in other orders.
		local GROUPS = {
			-- German, Italian and Spanish: accents, case, and a name that begins another.
			elite_breeds = { "Ächzer", "Brecher", "Éclair", "Furioso crumiro", "Furioso Feccia", "Ogryn", "Ogryn-Rudelführer",
				"Verräter-Schläger", "Verräter-Schroter" },
			-- Polish and Portuguese.
			special_breeds = { "Caçador Scab", "Cão Pestilento", "Chama", "Łamacz", "Mackowaty", "Mętostrzelec", "Zgniatacz",
				"Żniwiarz" },
			-- Scripts without accented Latin letters, after the Latin names, in the order of their codes.
			monster_breeds = { "Scab Captain", "Бастион", "Жнец", "クラッシャー", "收割者", "방패병" },
			ritualist_breeds = { "Same", "Same", "Same" },
		}
		local TAGS = { elite_breeds = "elite", special_breeds = "special", monster_breeds = "monster",
			ritualist_breeds = "ritualist", horde_breeds = "horde" }

		-- Every accented letter of the German, French, Italian, Spanish, Polish and Portuguese alphabets, between
		-- its plain letter's first and last name.
		local LETTERS = { { "a", "äàâáãąÄÀÂÁÃĄ" }, { "c", "çćÇĆ" }, { "e", "éèêëęÉÈÊËĘ" }, { "i", "îïìíÎÏÌÍ" }, { "l", "łŁ" },
			{ "n", "ñńÑŃ" }, { "o", "öôòóõÖÔÒÓÕ" }, { "s", "śŚ" }, { "u", "üùûúÜÙÛÚ" }, { "y", "ÿŸ" }, { "z", "źżŹŻ" } }

		GROUPS.horde_breeds = {}

		for _, entry in ipairs(LETTERS) do
			local plain, names = entry[1], GROUPS.horde_breeds
			local i = 0

			names[#names + 1] = plain .. "00"

			for letter in entry[2]:gmatch("[\195-\197][\128-\191]") do
				i = i + 1
				names[#names + 1] = letter .. ("%02d"):format(i)
			end

			t.eq(i, #entry[2] / 2, "every letter of " .. plain)
			names[#names + 1] = plain .. "99"
		end
		local seed = 7

		local function random(m)
			seed = (seed * 16807) % 2147483647

			return seed % m + 1
		end

		for round = 1, 12 do
			local breeds, localize, order = {}, {}, {}

			for group, names in pairs(GROUPS) do
				for i, name in ipairs(names) do
					order[#order + 1] = { group, i, name }
				end
			end

			for i = #order, 2, -1 do
				local k = random(i)

				order[i], order[k] = order[k], order[i]
			end

			for i, entry in ipairs(order) do
				-- The breeds' own names in another order too; only the ones of the same name go by them.
				local breed = entry[3] == "Same" and "same_" .. i or "breed_" .. (random(9000) + 1000) .. "_" .. i

				breeds[breed] = { name = breed, display_name = "loc_" .. breed, tags = { minion = true, [TAGS[entry[1]]] = true } }
				localize["loc_" .. breed] = entry[3]
			end

			local env = t.Env.new({ localize = localize, modules = { ["scripts/settings/breed/breeds"] = breeds } })

			env.mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")

			local Settings = dofile(t.root .. "tests/Healthbars/support/settings.lua")
			local data = env:load(MOD_DIR .. "Healthbars_data.lua")

			for group, names in pairs(GROUPS) do
				local shown, titles = {}, {}

				for i, heading in ipairs(widget_of(Settings, data, group).sub_widgets) do
					shown[i], titles[i] = env.mod:localize(heading.title), heading.title
				end

				t.same(shown, names, group .. ", round " .. round)

				if group == "ritualist_breeds" then
					local by_breed = { titles[1], titles[2], titles[3] }

					table.sort(by_breed)
					t.same(titles, by_breed, "enemies of the same name by their breeds' names")
				end
			end
		end
	end },

	{ "an enemy's own width: a switch under its Show health bar, off by default, and its slider under it, both texts in all 12 languages (UT-03, UT-20)",
		function(t)
		local Settings, data = load(t)
		local localization = load_localization(t)
		local n = 0

		Settings.walk(data.options.widgets, function(widget)
			local breed = widget.setting_id:match("^(.*)_show_healthbar$")

			if breed then
				n = n + 1
				t.same(widget.sub_widgets, { { setting_id = breed .. "_own_healthbar_width", title = "own_width",
					tooltip = "own_width_tooltip", type = "checkbox", default_value = false, sub_widgets = {
						{ setting_id = breed .. "_healthbar_width", title = "own_width_percent",
							tooltip = "own_width_percent_tooltip", type = "numeric", default_value = 100, range = { 50, 150 },
							step_size_value = 5 } } } }, breed)
			end
		end)
		t.ok(n >= 3, n .. " enemies")

		-- The width for all has the same range and steps.
		local slider = widget_of(Settings, data, "healthbar_width_scale")

		t.same({ slider.range, slider.step_size_value, slider.default_value }, { { 50, 150 }, 5, 100 })

		local WIDTHS = { en = "width", de = "breite", it = "larghezza", es = "anchura", pl = "szerokość",
			["pt-br"] = "largura", ja = "幅", ko = "너비", ["zh-cn"] = "宽度", ["zh-tw"] = "寬度", ru = "ирин", fr = "largeur" }

		for _, lang in ipairs(LANGUAGES) do
			local ok, title = pcall(string.format, localization.own_width_percent[lang])

			t.ok(ok and title:find("%", 1, true), lang .. ": the slider's title through DMF's string.format")

			for key, text in pairs({ switch = localization.own_width[lang], slider = title,
				tooltip = localization.own_width_tooltip[lang], slider_tooltip = localization.own_width_percent_tooltip[lang] }) do
				t.ok(text:lower():gsub("Szeroko", "szeroko"):find(WIDTHS[lang], 1, true) or text:lower():find("szeroko", 1, true),
					lang .. ", " .. key .. ": the word for width")
			end

			for _, key in ipairs({ "own_width_tooltip", "own_width_percent_tooltip" }) do
				local text = localization[key][lang]

				t.eq(text:find("%", 1, true), nil, lang .. ", " .. key .. ": a %")
				t.ok(text:find(localization.tab_general[lang], 1, true), lang .. ", " .. key .. ": the General tab")
			end
		end

		for _, word in ipairs({ "条", "宽", "敌", "单", "独", "设", "选项卡", "与", "为", "准" }) do
			for _, key in ipairs({ "own_width", "own_width_tooltip", "own_width_percent", "own_width_percent_tooltip" }) do
				t.eq(localization[key]["zh-tw"]:find(word, 1, true), nil, "zh-tw, " .. key .. ": " .. word)
			end
		end
	end },

	{ "the texts' settings under their three switches: place, order, ids, defaults, ranges and options (UT-03, increment 18b)", function(t)
		local Settings, data = load(t)
		local group = widget_of(Settings, data, "damage_number_settings")

		local function size(id)
			return { setting_id = id .. "_size", type = "numeric", default_value = 100, range = { 50, 200 }, step_size_value = 5,
				tooltip = id .. "_size_tooltip" }
		end

		local function color(id, ...)
			return { setting_id = id .. "_color", type = "color", default_value = { ... }, has_alpha = true,
				tooltip = id .. "_color_tooltip" }
		end

		local limits = { { text = "damage_number_limit_all", value = "all" } }

		for _, n in ipairs({ 1, 2, 3, 4, 5, 6, 8, 10 }) do
			limits[#limits + 1] = { text = "damage_number_limit_" .. n, value = n }
		end

		t.eq(group.type, "group")
		t.eq(group.tab, select(2, widget_of(Settings, data, "show_bar")).tab, "Show health bar's tab, General")
		t.same(group.sub_widgets, {
			{ setting_id = "show_damage_numbers", type = "checkbox", default_value = true, tooltip = "global_feature_setting_tooltip",
				sub_widgets = {
					{ setting_id = "damage_number_animation", type = "dropdown", default_value = "full",
						tooltip = "damage_number_animation_tooltip", options = {
							{ text = "damage_number_animation_full", value = "full" },
							{ text = "damage_number_animation_small", value = "small" },
							{ text = "damage_number_animation_off", value = "off" },
						} },
					{ setting_id = "damage_number_limit", type = "dropdown", default_value = "all", tooltip = "damage_number_limit_tooltip",
						options = limits },
					size("damage_number_normal"), color("damage_number_normal", 255, 255, 255, 255),
					size("damage_number_critical"), color("damage_number_critical", 255, 255, 165, 0),
					size("damage_number_weakspot"), color("damage_number_weakspot", 255, 255, 255, 0),
				} },
			{ setting_id = "show_dps", type = "checkbox", default_value = true, tooltip = "global_feature_setting_tooltip",
				sub_widgets = {
					{ setting_id = "dps_report_duration", type = "numeric", default_value = 3, range = { 0, 10 }, decimals_number = 1,
						step_size_value = 0.2 },
					size("dps_report"), color("dps_report", 255, 255, 255, 255),
				} },
			{ setting_id = "show_armour_type", type = "checkbox", default_value = true, tooltip = "global_feature_setting_tooltip",
				sub_widgets = { size("info_label"), color("info_label", 255, 255, 255, 255) } },
		})

		-- Each default colour is a table of its own.
		local seen = {}

		Settings.walk(group.sub_widgets, function(widget)
			local id = widget.setting_id

			if type(widget.default_value) == "table" then
				t.eq(seen[widget.default_value], nil, id .. ": a default shared with another setting")
				seen[widget.default_value] = true
			end

			-- An enemy's switches are found by these ends (HealthbarsEnemyFeatures.lua); a new setting with one of them would
			-- be hidden with an enemy's.
			for _, suffix in ipairs({ "_settings", "_enabled", "_show_healthbar", "_own_healthbar_width", "_healthbar_width",
				"_show_damage_numbers", "_show_dps", "_show_info_label", "_info_label_content", "_show_dots", "_show_debuffs" }) do
				t.ok(id:sub(-#suffix) ~= suffix, id .. " ends as an enemy's setting")
			end
		end)
	end },

	{ "the texts' default colours are the game's white, orange and yellow and its nameplates' text colour, and the ones the mod draws without a setting (increment 18b)",
		function(t)
		t.need_game_source()

		local Settings, data = load(t)
		local env = t.Env.new({ modules = { ["scripts/foundation/utilities/error"] = true, ["scripts/foundation/utilities/color"] = true } })

		-- The engine's constructor, which the game's file turns into its table of named colours.
		env.G.Color = function(a, r, g, b)
			return { a, r, g, b }
		end
		env.G.COLORS_INITIALIZED = false
		-- The game's constructor of a settings table.
		env.G.settings = function(_, values)
			return values
		end
		env:load_game("scripts/foundation/utilities/color")

		local Color = env.G.Color
		local nameplates = env:load_game("scripts/managers/ui/ui_font_settings").nameplates.text_color
		local core = t.Env.new()

		core.mod._localization = core:load(MOD_DIR .. "Healthbars_localization.lua")

		local dns = core:load(MOD_DIR .. "HealthbarsCore.lua").damage_number_settings

		for id, color in pairs({ damage_number_normal = { Color.white(255, true), dns.default_color, "white" },
			damage_number_critical = { Color.orange(255, true), dns.crit_color, "orange" },
			damage_number_weakspot = { Color.yellow(255, true), dns.weakspot_color, "yellow" },
			dps_report = { nameplates, "", "" }, info_label = { nameplates, "", "" } }) do
			t.same(widget_of(Settings, data, id .. "_color").default_value, { color[1][1], color[1][2], color[1][3], color[1][4] }, id)
			t.eq(color[2], color[3], id .. ": the colour's name in HealthbarsCore.lua")
		end
	end },

	{ "the texts' settings in all 12 languages: every title and option through DMF's string.format, the tooltips' default colours, the options' names (UT-20, increment 18b)",
		function(t)
		local Settings, data = load(t)
		local localization = load_localization(t)
		local group = widget_of(Settings, data, "damage_number_settings")
		local HEX = { damage_number_normal_color = "#FFFFFF", damage_number_critical_color = "#FFA500",
			damage_number_weakspot_color = "#FFFF00", dps_report_color = "#FFFFFF", info_label_color = "#FFFFFF" }
		local checked = 0

		-- As DMF shows a title, a dropdown's option and an explicit tooltip (dmf/scripts/mods/dmf/modules/core/options.lua).
		local function shown(key, lang)
			local text = localization[key] and localization[key][lang]

			t.ok(type(text) == "string" and #text > 0, lang .. ": no text for " .. tostring(key))

			local ok, out = pcall(string.format, text)

			t.ok(ok, lang .. ", " .. key .. ": " .. tostring(out))
			checked = checked + 1

			return out
		end

		local OLD = { show_damage_numbers = true, show_dps = true, show_armour_type = true, dps_report_duration = true }

		for _, lang in ipairs(LANGUAGES) do
			local heading, titles = shown("damage_number_settings", lang), {}

			t.ok(heading:find("DPS", 1, true) or heading:find("УВС", 1, true), lang .. ": the heading names the report: " .. heading)

			Settings.walk(group.sub_widgets, function(widget)
				local id = widget.setting_id

				if OLD[id] then
					return
				end

				local title, tooltip = shown(id, lang), shown(widget.tooltip, lang)
				local where = lang .. ", " .. id .. ": "

				t.eq(titles[title], nil, where .. "another setting has the same title")
				titles[title] = id
				t.eq(widget.title, nil)
				t.eq(tooltip:find("%", 1, true), nil, where .. "a % in the tooltip")

				if widget.type == "numeric" then
					-- The percent sign once, also after the formatting.
					local _, signs = title:gsub("%%", "")

					t.eq(signs, 1, where .. title)
					t.ok(tooltip:find("100", 1, true), where .. "the normal size")
				else
					t.eq(title:find("%", 1, true), nil, where .. title)
				end

				if widget.type == "color" then
					t.ok(tooltip:find(HEX[id], 1, true), where .. "the default colour's code")
					t.eq(select(2, tooltip:gsub("#%x%x%x%x%x%x", "")), 1, where .. "one colour's code")
					-- The page's row and the picker name it A; 0 hides, 255 is the default.
					t.ok(tooltip:find("A", 1, true) and tooltip:find("255", 1, true) and tooltip:find("[^%dF]0[^%d]"), where .. "the opacity")

					local d = widget.default_value

					t.eq(string.format("#%02X%02X%02X", d[2], d[3], d[4]), HEX[id])
				end

				for _, option in ipairs(widget.options or {}) do
					local text = shown(option.text, lang)

					if type(option.value) == "number" then
						t.eq(text, tostring(option.value))
					end
				end

				if id == "damage_number_animation" then
					for _, option in ipairs({ "small", "off" }) do
						t.ok(tooltip:find(shown("damage_number_animation_" .. option, lang), 1, true), where .. "the tooltip names '" .. option .. "'")
					end

					t.ok(tooltip:find("0[.,]2"), where .. "the 0.2 s")
				end

				-- A text of its own in every other language.
				if lang ~= "en" then
					t.ok(tooltip ~= localization[widget.tooltip].en and title ~= shown(id, "en"), where .. "the English text")
				end
			end)
		end

		t.ok(checked > 12 * 35, checked .. " texts")
	end },

	{ "an enemy's own width reaches its features: only with its switch and its healthbar on, rounded and within the range, live, no other enemy's, and its mutator variant's too",
		function(t)
		local Settings, data = load(t)
		local settings = {}

		for _, entry in ipairs(Settings.describe(data)) do
			settings[entry.id] = entry.default
		end

		-- The game's mutator variant of the Dreg Ritualist, which shares that enemy's settings.
		local Breeds = dofile(t.root .. "tests/Healthbars/fixtures/breeds.lua")

		Breeds.chaos_mutator_ritualist = { name = "chaos_mutator_ritualist", tags = Breeds.cultist_ritualist.tags }

		local env = t.Env.new({ settings = settings, modules = { ["scripts/settings/breed/breeds"] = Breeds } })
		local get = env.mod.get

		-- Whatever order the breeds come in, no variant may ask for settings of its own.
		env.mod.get = function(self, id)
			t.eq(id:find("mutator", 1, true), nil, "read " .. id)

			return get(self, id)
		end
		env.mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")
		env:load(MOD_DIR .. "Healthbars.lua")

		-- The features by breed, which the runtime's records read.
		local features = upvalue(upvalue(env.mod.on_setting_changed, "cache_breed_features"), "breed_features_by_breed")
		local breed, other = "cultist_ritualist", nil

		for name in pairs(features) do
			if name ~= breed and settings[name .. "_own_healthbar_width"] ~= nil then
				other = name
			end
		end

		local function set(suffix, value)
			settings[breed .. suffix] = value
			env.mod.on_setting_changed(breed .. suffix)
		end

		t.ok(other)
		t.eq(features.chaos_mutator_ritualist, features[breed], "one table for both")
		t.eq(features[breed].width_percent, false, "none by default")
		set("_healthbar_width", 75)
		t.eq(features[breed].width_percent, false, "the switch is off")
		set("_own_healthbar_width", true)
		t.eq(features[breed].width_percent, 75)
		t.eq(features[other].width_percent, false, "another enemy's")

		for _, case in ipairs({ { 100, 100 }, { 83, 83 }, { 62.5, 63 }, { 20, 50 }, { 999, 150 } }) do
			set("_healthbar_width", case[1])
			t.eq(features[breed].width_percent, case[2], "saved " .. case[1])
		end

		set("_show_healthbar", false)
		t.eq(features[breed].width_percent, false, "without its healthbar the setting is hidden")
		set("_show_healthbar", true)
		t.eq(features[breed].width_percent, 150)
		set("_own_healthbar_width", false)
		t.eq(features[breed].width_percent, false)
	end },

	-- UT-06. Checked once against 26.10.24's own files: the same result in all 128 cases.
	{ "settings saved by 26.10.24 stay as they are; those of older versions change as 26.10.24 changed them", function(t)
		local DEFAULTS = {}

		for _, entry in ipairs(dofile(t.root .. "tests/Healthbars/fixtures/settings_26_10_24.lua")) do
			DEFAULTS[entry.id] = entry.default
		end

		-- What an enemy's one display mode of old meant: enabled, DoTs, debuffs.
		local MODES = {
			full = { true, true, true }, disabled = { false, true, true }, healthbar_only = { true, false, false },
			healthbar_dots = { true, true, false }, healthbar_debuffs = { true, false, true },
			[true] = { true, true, true }, [false] = { false, true, true }, nonsense = false,
		}
		local HOUND = "chaos_hound"

		for mode, meant in pairs(MODES) do
			for _, version in ipairs({ "none", 0, 1, 2 }) do
				for _, numbers in ipairs({ true, false }) do
					for _, label in ipairs({ "enemy_name", "armour_type" }) do
						local settings, expected = {}, {}
						local name = ("mode %s, version %s, numbers %s, %s"):format(tostring(mode), tostring(version),
							tostring(numbers), label)

						for id, value in pairs(DEFAULTS) do
							settings[id] = value
						end

						settings.enemy_features_schema_version = version ~= "none" and version or nil
						settings.show_damage_numbers = numbers
						settings.show_dps = true
						settings.show_armour_type_display = label
						settings[HOUND] = mode
						-- What the player's own choices of a newer version would be: only versions before 1 lose them.
						settings[HOUND .. "_show_dps"] = false

						for id, value in pairs(settings) do
							expected[id] = value
						end

						if meant and (version == "none" or version == 0) then
							expected[HOUND .. "_enabled"] = meant[1]
							expected[HOUND .. "_show_healthbar"] = true
							expected[HOUND .. "_show_damage_numbers"] = true
							expected[HOUND .. "_show_dps"] = true
							expected[HOUND .. "_show_info_label"] = true
							expected[HOUND .. "_info_label_content"] = label
							expected[HOUND .. "_show_dots"] = meant[2]
							expected[HOUND .. "_show_debuffs"] = meant[3]
						end

						if version ~= 2 then
							expected.show_dps = numbers
						end

						expected.enemy_features_schema_version = 2

						local env = t.Env.new({ settings = settings })

						env.mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")
						env:load(MOD_DIR .. "Healthbars.lua")
						t.same(settings, expected, name)
					end
				end
			end
		end
	end },

	-- UT-07
	{ "a changed setting, a reset, the mod's enable and a new game state each empty the settings cache", function(t)
		local env = t.Env.new({ settings = { outlined_numbers = "off" } })
		local io_dofile = env.mod.io_dofile
		local Core

		env.mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")
		env.mod.io_dofile = function(self, path, ...)
			local loaded = io_dofile(self, path, ...)

			if path:find("HealthbarsCore", 1, true) then
				Core = loaded
			end

			return loaded
		end
		env:load(MOD_DIR .. "Healthbars.lua")

		local cache

		for i = 1, 60 do
			local name, value = debug.getupvalue(Core.on_settings_changed, i)

			if name == "settings_cache" then
				cache = value
			end
		end

		t.ok(cache, "no settings cache")

		for _, event in ipairs({ { "on_setting_changed", "outlined_numbers" }, { "on_settings_reset" }, { "on_enabled" },
			{ "on_game_state_changed", "enter", "StateGameplay" } }) do
			local revision = Core.get_settings_revision()

			cache.planted = "stale"
			env.mod[event[1]](event[2], event[3])
			t.eq(cache.planted, nil, event[1])
			t.ok(Core.get_settings_revision() > revision, event[1])
		end
	end },
}
