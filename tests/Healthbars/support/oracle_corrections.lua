-- The intended differences from the status indicators' oracle (fixtures/legacy/HealthbarMarker_ddf28d8.lua):
-- each correction a later increment makes on purpose, written as edits to the oracle's text. The
-- parity pair (support/status_parity.lua), the probe (support/status_probe.lua) and the oracle's
-- mutants (support/status_mutants.lua) run the oracle with every correction applied in memory; the
-- file on disk stays ddf28d8's (test_status_parity.lua pins its hash). So the parity still demands
-- full equality: a difference that no correction makes fails as before, and test_status_parity.lua
-- shows each correction is needed (the scenarios fail without it).
--
-- A correction is { name, commit = the commit that makes the change, scenarios = the prefix of the
-- scenario names that show it, edits = { { find, replace }, ... } }. Each `find` is plain text (LF
-- line ends) that must occur exactly once in the oracle's text as the corrections before it left it,
-- so a correction whose anchor moved fails loudly.

local Corrections = {}

Corrections.LEGACY_PATH = "tests/Healthbars/fixtures/legacy/HealthbarMarker_ddf28d8.lua"

-- In the order they apply.
Corrections.LIST = {
	-- Increment 7: each Enfeeble template multiplies, as the game does (two of them x1.21), where the
	-- oracle counted x1.10 once while any of them was there.
	{
		name = "enfeeble_per_template",
		commit = "7d",
		scenarios = "B damage taken values, icon_text",
		edits = { {
			"\tif _has_any_named_buff(buff_extension, ENFEEBLE_SMITE_TARGET_BUFFS) then\n" ..
				"\t\ttotal_multiplier = total_multiplier * 1.10 -- enfeeble electrocuted damage taken multiplier\n" ..
				"\tend\n",
			"\tfor hb_k = 1, #ENFEEBLE_SMITE_TARGET_BUFFS do\n" ..
				"\t\tif (buff_extension:current_stacks(ENFEEBLE_SMITE_TARGET_BUFFS[hb_k]) or 0) > 0 then\n" ..
				"\t\t\ttotal_multiplier = total_multiplier * 1.10 -- increment 7: each Enfeeble template\n" ..
				"\t\tend\n" ..
				"\tend\n",
		} },
	},
	-- Increment 7: the Arbitrator's Remote Detonation shock (adamant_whistle_electrocution, x1.10),
	-- after Enfeeble.
	{
		name = "remote_detonation",
		commit = "7e",
		scenarios = "B damage taken values, icon_text",
		edits = { {
			"\n\tlocal percent = (total_multiplier - 1) * 100\n",
			"\n\t-- increment 7: Remote Detonation's shock\n" ..
				"\tif (buff_extension:current_stacks(\"adamant_whistle_electrocution\") or 0) > 0 then\n" ..
				"\t\ttotal_multiplier = total_multiplier * 1.10\n" ..
				"\tend\n\n" ..
				"\tlocal percent = (total_multiplier - 1) * 100\n",
		} },
	},
	-- Increment 7: the Mortis Zealot's next-hit debuff (hordes_buff_increase_next_hit_damage,
	-- damage_taken_modifier +2.5), after the other additions.
	{
		name = "next_hit",
		commit = "7f",
		scenarios = "B damage taken values, icon_text",
		edits = { {
			"per_stack = 0.15, cap = 1 }, -- Servo-Skull attack\n}\n",
			"per_stack = 0.15, cap = 1 }, -- Servo-Skull attack\n" ..
				"\t{ name = \"hordes_buff_increase_next_hit_damage\", per_stack = 2.50, cap = 1 }, " ..
				"-- increment 7: Mortis next hit\n" ..
				"}\n",
		} },
	},
	-- Increment 7: the Icon of Purity against monsters and captains, after Remote Detonation's shock:
	-- x1.15, or x1.30 when the template's own switch function picks its second table. The values are
	-- literals here; the engine reads them from the template.
	{
		name = "icon_of_purity",
		commit = "7g",
		scenarios = "B Icon of Purity tiers",
		edits = { {
			"\n\tlocal percent = (total_multiplier - 1) * 100\n",
			"\n\t-- increment 7: Icon of Purity vs monsters and captains, its tier by the template's own function\n" ..
				"\tif (buff_extension:current_stacks(\"dauntless_ability_banner_vs_monsters_damage_taken_multiplier\") " ..
				"or 0) > 0 then\n" ..
				"\t\tlocal hb_tier = 1\n" ..
				"\t\tlocal hb_buffs = buff_extension._buffs or buff_extension:buffs()\n\n" ..
				"\t\tfor hb_i = 1, #hb_buffs do\n" ..
				"\t\t\tlocal hb_buff = hb_buffs[hb_i]\n" ..
				"\t\t\tlocal hb_template = hb_buff.template and hb_buff:template() or hb_buff._template\n\n" ..
				"\t\t\tif hb_template and hb_template.name == " ..
				"\"dauntless_ability_banner_vs_monsters_damage_taken_multiplier\" then\n" ..
				"\t\t\t\tlocal hb_data = hb_buff.template_data and hb_buff:template_data() or hb_buff._template_data\n" ..
				"\t\t\t\tlocal hb_context = hb_buff.template_context and hb_buff:template_context() or " ..
				"hb_buff._template_context\n\n" ..
				"\t\t\t\thb_tier = hb_template.conditional_switch_stat_buffs_func(hb_data, hb_context)\n\n" ..
				"\t\t\t\tbreak\n" ..
				"\t\t\tend\n" ..
				"\t\tend\n\n" ..
				"\t\ttotal_multiplier = total_multiplier * (hb_tier == 2 and 1.30 or 1.15)\n" ..
				"\tend\n\n" ..
				"\tlocal percent = (total_multiplier - 1) * 100\n",
		} },
	},
	-- Increment 7: the Hive Scum passives' Brittleness stacks (Crack Shot, Structural Damage), 10 % a
	-- stack, 2 stacks, 5 s each, after the oracle's Brittleness sources.
	{
		name = "hive_scum",
		commit = "7h",
		scenarios = "B Hive Scum Brittleness",
		edits = { {
			"per_stack = 75.0, cap = 6 },\n}\n",
			"per_stack = 75.0, cap = 6 },\n" ..
				"\t{ name = \"broker_passive_ranged_apply_brittleness_stack\", " ..
				"per_stack = 10.0, cap = 2, duration = 5 }, -- increment 7\n" ..
				"\t{ name = \"broker_passive_melee_apply_brittleness_stack\", " ..
				"per_stack = 10.0, cap = 2, duration = 5 },\n" ..
				"}\n",
		} },
	},
	-- Increment 13: Sanctification (holy), a DoT after Phosphor Burn, modelled on Burn's: its own
	-- setting, Stacks, Time (s) and Icon only. Time (s) is the stacks times 1 s, the timer model's
	-- row for Sanctification (one stack drains per 1 s interval), restated here as a literal (the
	-- engine has it in its registry), and worked out at a poll in Time (s), as Chordclaw Bleed's.
	{
		name = "sanctification",
		commit = "13-3",
		scenarios = "B Sanctification",
		edits = {
			{
				'local DOT_ORDER = { "bleed", "chordclaw_bleed", "burn", "phosphor_burn", "warpfire", ' ..
					'"toxin" }\n',
				'local DOT_ORDER = { "bleed", "chordclaw_bleed", "burn", "phosphor_burn", "sanctification", "warpfire", ' ..
					'"toxin" }\n',
			},
			{
				"\t{\n\t\tid = \"warpfire\",\n\t\tneeds_buffs = true,\n",
				"\t{\n" ..
					"\t\tid = \"sanctification\", -- increment 13\n" ..
					"\t\tneeds_buffs = true,\n" ..
					"\t\tsetting = \"sanctification\",\n" ..
					"\t\tis_dot = true,\n" ..
					"\t\tdisplay_setting = \"sanctification_display\",\n" ..
					"\t\tdisplay_default = \"stacks\",\n" ..
					"\t\ticon = function() return mod.textures and mod.textures.sanctification end,\n" ..
					"\t\tcolor = function() return mod.colors and mod.colors.sanctification end,\n" ..
					"\t\tpoll = function(buff_extension)\n" ..
					"\t\t\tlocal stacks = buff_extension:current_stacks(\"holy\") or 0\n" ..
					"\t\t\tif stacks <= 0 then\n" ..
					"\t\t\t\treturn nil\n" ..
					"\t\t\tend\n\n" ..
					"\t\t\tlocal mode = _setting(\"sanctification_display\") or \"stacks\"\n" ..
					"\t\t\tlocal time_left = mode == \"time\" and stacks * 1 or nil -- 1 s a stack\n\n" ..
					"\t\t\treturn { stacks = stacks, time_left = time_left }\n" ..
					"\t\tend,\n" ..
					"\t\ttext = function(data)\n" ..
					"\t\t\tlocal mode = _setting(\"sanctification_display\") or \"stacks\"\n\n" ..
					"\t\t\tif mode == \"icon_only\" then\n" ..
					"\t\t\t\treturn \"\"\n" ..
					"\t\t\telseif mode == \"time\" then\n" ..
					"\t\t\t\tif data.time_left == nil then\n" ..
					"\t\t\t\t\treturn \"\"\n" ..
					"\t\t\t\tend\n\n" ..
					"\t\t\t\tlocal secs = math_ceil(data.time_left)\n" ..
					"\t\t\t\treturn secs > 0 and tostring(secs) or \"0\"\n" ..
					"\t\t\tend\n\n" ..
					"\t\t\treturn tostring(data.stacks or \"\")\n" ..
					"\t\tend,\n" ..
					"\t},\n" ..
					"\t{\n\t\tid = \"warpfire\",\n\t\tneeds_buffs = true,\n",
			},
		},
	},
}

-- support/status_mutants.lua, loaded on first use: it loads this file in turn.
local Mutants

local function mutants(t)
	if not Mutants then
		Mutants = dofile(t.root .. "tests/Healthbars/support/status_mutants.lua")
	end

	return Mutants
end

-- `text` with every correction of `list` applied in order but the one named `skip` (nil: none);
-- an unknown `skip` or an edit that does not apply exactly once is an error.
function Corrections.apply(t, text, list, skip)
	local apply = mutants(t).apply
	local skipped = skip == nil

	for i = 1, #list do
		local correction = list[i]

		if correction.name == skip then
			skipped = true
		else
			local ok, result = pcall(apply, text, correction.edits)

			if not ok then
				error("oracle correction " .. tostring(correction.name) .. ": " .. tostring(result), 2)
			end

			text = result
		end
	end

	if not skipped then
		error("no oracle correction " .. tostring(skip), 2)
	end

	return text
end

-- The oracle's text (LF line ends) with every correction but `skip`.
function Corrections.text(t, skip)
	return Corrections.apply(t, mutants(t).text(t, Corrections.LEGACY_PATH), Corrections.LIST, skip)
end

return Corrections
