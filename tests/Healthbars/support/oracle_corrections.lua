-- The intended differences from the status indicators' oracle (fixtures/legacy/HealthbarMarker_ddf28d8.lua):
-- each correction a later increment makes on purpose, written as edits to the oracle's text. The
-- parity pair (support/status_parity.lua), the probe (support/status_probe.lua) and the oracle's
-- mutants (support/status_mutants.lua) run the oracle with every correction applied in memory; the
-- file on disk stays ddf28d8's (test_status_parity.lua pins its hash). So the parity still demands
-- full equality: a difference that no correction makes fails as before, and test_status_parity.lua
-- shows each correction is needed (the scenarios fail without it).
--
-- A correction is { name, commit = the commit that makes the change, scenarios = the prefix of the
-- scenario names that show it, edits = { { find, replace }, ... }, requires = the name of an earlier
-- correction whose text it edits (optional) }. Each `find` is plain text (LF line ends) that must
-- occur exactly once in the oracle's text as the corrections before it left it, so a correction
-- whose anchor moved fails loudly. A correction left out leaves out every correction that requires
-- it, directly or not.
--
-- Increment 14's corrections (the timer model, #157) call the reference model
-- (support/timer_reference.lua, Ref.oracle) on the same buffs, through the global hb_timer that
-- support/status_parity.lua gives the oracle's environment, with its gameplay clock; the current
-- side's engines read the same clock (Status.set_clock), so a host's drain is exact on both sides,
-- and an estimate on both without the buff's ticks (the methods-only buffs). The pair runs the
-- default buff extension, a host.
--
-- MARKER_LIST holds the same for 998ccc2's marker file (fixtures/legacy/HealthbarMarker_998ccc2.lua), which the twin of
-- test_r_parity.lua and the bench's parity.lua --texts run against Path R. There `scenarios` names the twin's scripted
-- cases, separated by commas, each of which shows that the correction is needed. The status parity pair does not need it:
-- both its sides are markers.

local Corrections = {}

Corrections.LEGACY_PATH = "tests/Healthbars/fixtures/legacy/HealthbarMarker_ddf28d8.lua"
Corrections.MARKER_PATH = "tests/Healthbars/fixtures/legacy/HealthbarMarker_998ccc2.lua"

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
	-- Increment 14: a window's length is its buff's duration() (buff.lua:579-596): the template's
	-- duration plus extra_duration, times an interval buff's burning-duration multiplier, where the
	-- oracle took the template's duration.
	{
		name = "timer_window",
		commit = "14-3a",
		scenarios = "A timer window",
		edits = { {
			"\t\t\t\t\tlocal left = cfg.duration * progress\n",
			"\t\t\t\t\tlocal left = progress * hb_timer.duration(buff_extension, cfg.name) -- increment 14\n",
		} },
	},
	-- Increment 14: Chordclaw Bleed's and Phosphor Burn's Time (s) is the host's drain: from the
	-- window's end to the first tick after it, then an interval per further stack, where the oracle
	-- counted the window alone and showed nothing once it was over; an estimate ("~") without the
	-- buff's ticks.
	{
		name = "timer_drain",
		commit = "14-3a",
		scenarios = "A chordclaw_bleed chordclaw_bleed_display=time",
		edits = {
			{
				"_min_remaining_time_for_templates(buff_extension, CHORDCLAW_BLEED_BUFFS) or nil",
				"hb_timer.drain(buff_extension, \"bleed_long\") or nil -- increment 14",
			},
			{
				"_min_remaining_time_for_templates(buff_extension, PHOSPHOR_BURN_BUFFS) or nil",
				"hb_timer.drain(buff_extension, \"phosphor_burn\") or nil -- increment 14",
			},
			{
				"\t\t\tif (_setting(\"chordclaw_bleed_display\") or \"stacks\") == \"time\" then\n" ..
					"\t\t\t\tif data.time_left == nil then\n" ..
					"\t\t\t\t\treturn \"\"\n" ..
					"\t\t\t\tend\n\n" ..
					"\t\t\t\tlocal secs = math_ceil(data.time_left or 0)\n" ..
					"\t\t\t\treturn secs > 0 and tostring(secs) or \"0\"\n",
				"\t\t\tif (_setting(\"chordclaw_bleed_display\") or \"stacks\") == \"time\" then\n" ..
					"\t\t\t\treturn hb_timer.text(data.time_left) -- increment 14\n",
			},
			{
				"\t\t\tif (_setting(\"phosphor_burn_display\") or \"icon_only\") == \"time\" then\n" ..
					"\t\t\t\tif data.time_left == nil then\n" ..
					"\t\t\t\t\treturn \"\"\n" ..
					"\t\t\t\tend\n\n" ..
					"\t\t\t\tlocal secs = math_ceil(data.time_left or 0)\n" ..
					"\t\t\t\treturn secs > 0 and tostring(secs) or \"0\"\n",
				"\t\t\tif (_setting(\"phosphor_burn_display\") or \"icon_only\") == \"time\" then\n" ..
					"\t\t\t\treturn hb_timer.text(data.time_left) -- increment 14\n",
			},
		},
	},
	-- Increment 14: Brittleness from sources without a duration alone (the Mortis grenade's, which lasts
	-- until the enemy dies) shows no number, where the oracle showed "0".
	{
		name = "timer_no_duration",
		commit = "14-3a",
		scenarios = "A timer no duration",
		edits = { {
			"\n\treturn 0\nend\n\nlocal function _melee_damage_taken_color(sources)\n",
			"\n\treturn nil -- increment 14: no duration, no time\nend\n\nlocal function _melee_damage_taken_color(sources)\n",
		} },
	},
	-- Increment 14 (its decision D5): Sanctification's Time (s) is the host's drain, as every DoT's,
	-- where increment 13 counted its stacks x 1 s.
	{
		name = "timer_sanctification",
		commit = "14-3a",
		requires = "sanctification",
		scenarios = "A sanctification sanctification_display=time",
		edits = {
			{
				"\t\t\tlocal time_left = mode == \"time\" and stacks * 1 or nil -- 1 s a stack\n",
				"\t\t\tlocal time_left = mode == \"time\" and hb_timer.drain(buff_extension, \"holy\") or nil -- increment 14\n",
			},
			{
				"\t\t\t\tlocal secs = math_ceil(data.time_left)\n" ..
					"\t\t\t\treturn secs > 0 and tostring(secs) or \"0\"\n",
				"\t\t\t\treturn hb_timer.text(data.time_left) -- increment 14\n",
			},
		},
	},
	-- Increment 14 (its decision D6): while holy's pause holds (its conditional_infinite_duration_func,
	-- the buff's _infinite_duration_enabled, buff.lua:36-50), Sanctification's time is unknown: "?".
	{
		name = "timer_paused",
		commit = "14-3a",
		requires = "timer_sanctification",
		scenarios = "B timer paused",
		edits = { {
			"and hb_timer.drain(buff_extension, \"holy\") or nil -- increment 14\n",
			"and (hb_timer.paused(buff_extension, \"holy\") or hb_timer.drain(buff_extension, \"holy\")) or nil " ..
				"-- increment 14\n",
		} },
	},
	-- Increment 14 (#159, its decision D2): Bleed, Burn, Warpfire and Toxin gain Time (s), each a drain
	-- as Chordclaw Bleed's (the host's: from the window's end to the first tick after it, then an
	-- interval per further stack), with the setting each already had, Warpfire's new one
	-- (warpfire_display, Stacks or Time (s)), where the oracle showed their stacks in every mode but
	-- Icon only. Burn is unknown ("?") while flamer_assault's infinite-duration keyword holds, as
	-- Sanctification is (timer_paused); Toxin's time is its last template's.
	{
		name = "time_bleed",
		commit = "14-4",
		scenarios = "A bleed bleed_display=time",
		edits = {
			{
				"\t\t\tlocal stacks = buff_extension:current_stacks(\"bleed\") or 0\n" ..
					"\t\t\treturn stacks > 0 and { stacks = stacks } or nil\n",
				"\t\t\tlocal stacks = buff_extension:current_stacks(\"bleed\") or 0\n" ..
					"\t\t\tif stacks <= 0 then\n" ..
					"\t\t\t\treturn nil\n" ..
					"\t\t\tend\n\n" ..
					"\t\t\tlocal time_left = (_setting(\"bleed_display\") or \"stacks\") == \"time\" and\n" ..
					"\t\t\t\thb_timer.drain(buff_extension, \"bleed\") or nil -- increment 14\n\n" ..
					"\t\t\treturn { stacks = stacks, time_left = time_left }\n",
			},
			{
				"\t\t\treturn (_setting(\"bleed_display\") or \"stacks\") == \"icon_only\" and \"\" or " ..
					"tostring(data.stacks or \"\")\n",
				"\t\t\tlocal mode = _setting(\"bleed_display\") or \"stacks\"\n\n" ..
					"\t\t\tif mode == \"time\" then\n" ..
					"\t\t\t\treturn hb_timer.text(data.time_left) -- increment 14\n" ..
					"\t\t\tend\n\n" ..
					"\t\t\treturn mode == \"icon_only\" and \"\" or tostring(data.stacks or \"\")\n",
			},
		},
	},
	{
		name = "time_burn",
		commit = "14-4",
		scenarios = "A burn burn_display=time",
		edits = {
			{
				"\t\t\tlocal stacks = buff_extension:current_stacks(\"flamer_assault\") or 0\n" ..
					"\t\t\treturn stacks > 0 and { stacks = stacks } or nil\n",
				"\t\t\tlocal stacks = buff_extension:current_stacks(\"flamer_assault\") or 0\n" ..
					"\t\t\tif stacks <= 0 then\n" ..
					"\t\t\t\treturn nil\n" ..
					"\t\t\tend\n\n" ..
					"\t\t\tlocal time_left = (_setting(\"burn_display\") or \"stacks\") == \"time\" and\n" ..
					"\t\t\t\t(hb_timer.paused(buff_extension, \"flamer_assault\") or\n" ..
					"\t\t\t\t\thb_timer.drain(buff_extension, \"flamer_assault\")) or nil -- increment 14\n\n" ..
					"\t\t\treturn { stacks = stacks, time_left = time_left }\n",
			},
			{
				"\t\t\treturn (_setting(\"burn_display\") or \"stacks\") == \"icon_only\" and \"\" or " ..
					"tostring(data.stacks or \"\")\n",
				"\t\t\tlocal mode = _setting(\"burn_display\") or \"stacks\"\n\n" ..
					"\t\t\tif mode == \"time\" then\n" ..
					"\t\t\t\treturn hb_timer.text(data.time_left) -- increment 14\n" ..
					"\t\t\tend\n\n" ..
					"\t\t\treturn mode == \"icon_only\" and \"\" or tostring(data.stacks or \"\")\n",
			},
		},
	},
	{
		name = "time_warpfire",
		commit = "14-4",
		scenarios = "A warpfire warpfire_display=time",
		edits = {
			{
				"\t\t\tlocal stacks = buff_extension:current_stacks(\"warp_fire\") or 0\n" ..
					"\t\t\treturn stacks > 0 and { stacks = stacks } or nil\n",
				"\t\t\tlocal stacks = buff_extension:current_stacks(\"warp_fire\") or 0\n" ..
					"\t\t\tif stacks <= 0 then\n" ..
					"\t\t\t\treturn nil\n" ..
					"\t\t\tend\n\n" ..
					"\t\t\tlocal time_left = (_setting(\"warpfire_display\") or \"stacks\") == \"time\" and\n" ..
					"\t\t\t\thb_timer.drain(buff_extension, \"warp_fire\") or nil -- increment 14\n\n" ..
					"\t\t\treturn { stacks = stacks, time_left = time_left }\n",
			},
			{
				"\t\ttext = function(data) return tostring(data.stacks or \"\") end,\n\t},\n\t{\n\t\tid = \"toxin\",\n",
				"\t\ttext = function(data)\n" ..
					"\t\t\tif (_setting(\"warpfire_display\") or \"stacks\") == \"time\" then\n" ..
					"\t\t\t\treturn hb_timer.text(data.time_left) -- increment 14\n" ..
					"\t\t\tend\n\n" ..
					"\t\t\treturn tostring(data.stacks or \"\")\n" ..
					"\t\tend,\n\t},\n\t{\n\t\tid = \"toxin\",\n",
			},
		},
	},
	{
		name = "time_toxin",
		commit = "14-4",
		scenarios = "A toxin toxin_display=time",
		edits = {
			{
				"\t\t\treturn toxin_stacks > 0 and { stacks = toxin_stacks } or nil\n",
				"\t\t\tif toxin_stacks <= 0 then\n" ..
					"\t\t\t\treturn nil\n" ..
					"\t\t\tend\n\n" ..
					"\t\t\tlocal time_left = (_setting(\"toxin_display\") or \"stacks\") == \"time\" and\n" ..
					"\t\t\t\thb_timer.last(buff_extension, \"neurotoxin_interval_buff\", \"neurotoxin_interval_buff2\",\n" ..
					"\t\t\t\t\t\"neurotoxin_interval_buff3\", \"exploding_toxin_interval_buff\") or nil -- increment 14\n\n" ..
					"\t\t\treturn { stacks = toxin_stacks, time_left = time_left }\n",
			},
			{
				"\t\t\treturn (_setting(\"toxin_display\") or \"stacks\") == \"icon_only\" and \"\" or " ..
					"tostring(data.stacks or \"\")\n",
				"\t\t\tlocal mode = _setting(\"toxin_display\") or \"stacks\"\n\n" ..
					"\t\t\tif mode == \"time\" then\n" ..
					"\t\t\t\treturn hb_timer.text(data.time_left) -- increment 14\n" ..
					"\t\t\tend\n\n" ..
					"\t\t\treturn mode == \"icon_only\" and \"\" or tostring(data.stacks or \"\")\n",
			},
		},
	},
	-- Increment 16 (#158): no text breaks into two lines. By its number of characters a text's size is
	-- capped, and above the largest size that fits the slot's 25 units its box is 29 wide: a centred
	-- one's 2 further to each side, a right-aligned one's 4 to the left (the pass is centred on its
	-- offset). The sizes are literals here too.
	{
		name = "one_line",
		commit = "16",
		scenarios = "A bleed bleed_display=stacks",
		edits = {
			{
				"local function _set_style_color(style_color, src_color)\n",
				"local HB_LARGEST = { 24, 23, 16, 12, 8 } -- increment 16\n" ..
					"local HB_NARROW = { 24, 20, 14, 10, 6 }\n\n" ..
					"local function hb_one_line(stacks_style, text)\n" ..
					"\tlocal length = math.min(#text, 5)\n\n" ..
					"\tif length > 0 then\n" ..
					"\t\tif stacks_style.font_size > HB_NARROW[length] then\n" ..
					"\t\t\tstacks_style.size[1] = 29\n\n" ..
					"\t\t\tif stacks_style.text_horizontal_alignment == \"right\" then\n" ..
					"\t\t\t\tstacks_style.offset[1] = stacks_style.offset[1] - 2\n" ..
					"\t\t\tend\n" ..
					"\t\tend\n\n" ..
					"\t\tstacks_style.font_size = math.min(stacks_style.font_size, HB_LARGEST[length])\n" ..
					"\tend\n" ..
					"end\n\n" ..
					"local function _set_style_color(style_color, src_color)\n",
			},
			{
				"\t\t\t\t-- Electrocution: no text\n" ..
					"\t\t\t\tif debuff.type == \"electrocuted\" then\n" ..
					"\t\t\t\t\tcontent[stacks_id] = \"\"\n" ..
					"\t\t\t\tend\n",
				"\t\t\t\t-- Electrocution: no text\n" ..
					"\t\t\t\tif debuff.type == \"electrocuted\" then\n" ..
					"\t\t\t\t\tcontent[stacks_id] = \"\"\n" ..
					"\t\t\t\tend\n\n" ..
					"\t\t\t\tif stacks_style then\n" ..
					"\t\t\t\t\thb_one_line(stacks_style, content[stacks_id]) -- increment 16\n" ..
					"\t\t\t\tend\n",
			},
			{
				"\t\t\tif rule and mode == rule.center_on then\n" ..
					"\t\t\t\t_center_small_text(stacks_style, content[stacks_id])\n" ..
					"\t\t\tend\n\n" ..
					"\t\t\tif debuff.type == \"electrocuted\" then\n" ..
					"\t\t\t\tcontent[stacks_id] = \"\"\n" ..
					"\t\t\tend\n",
				"\t\t\tif rule and mode == rule.center_on then\n" ..
					"\t\t\t\t_center_small_text(stacks_style, content[stacks_id])\n" ..
					"\t\t\tend\n\n" ..
					"\t\t\tif debuff.type == \"electrocuted\" then\n" ..
					"\t\t\t\tcontent[stacks_id] = \"\"\n" ..
					"\t\t\tend\n\n" ..
					"\t\t\tif stacks_style then\n" ..
					"\t\t\t\thb_one_line(stacks_style, content[stacks_id]) -- increment 16\n" ..
					"\t\t\tend\n",
			},
			-- A write puts every slot's box back first: the slot's own, at its icon's place.
			{
				"\tcontent.healthbars_indicator_active = true\n" ..
					"\t_clear_boss_indicator_slots(content, style)\n",
				"\tcontent.healthbars_indicator_active = true\n" ..
					"\t_clear_boss_indicator_slots(content, style)\n\n" ..
					"\tfor slot = 1, max_slots_used do -- increment 16\n" ..
					"\t\tlocal slot_data = BOSS_INDICATOR_SLOT_CACHE[slot]\n" ..
					"\t\tlocal icon_style, stacks_style = style[slot_data.icon_id], style[slot_data.stacks_id]\n\n" ..
					"\t\tif icon_style and stacks_style then\n" ..
					"\t\t\tstacks_style.size[1], stacks_style.offset[1] = ICON_SIZE, icon_style.offset[1]\n" ..
					"\t\tend\n" ..
					"\tend\n",
			},
		},
	},
}

Corrections.MARKER_LIST = {
	-- Increment 19: the fade waits for the window. While it is open the healthbar shows in full, also after the last
	-- indicator's end and after a hit during the fade-out, where the marker's fade ran on under the open
	-- window and the healthbar then jumped back to full strength.
	{
		name = "fade_after_window",
		commit = "19",
		scenarios = "appear_change_end, fade_refilled",
		edits = { {
			"\t\t\tif not content.visibility_delay then\n" ..
				"\t\t\t\tcontent.fade_delay = dns.fade_delay\n" ..
				"\t\t\tend\n",
			"\t\t\tcontent.fade_delay = not content.visibility_delay and dns.fade_delay or nil -- none under an open window\n",
		} },
	},
	-- Increment 19: damage numbers count down whether they are drawn or not, where the marker's stood still while it was
	-- out of view (marker.draw false). marker.hb_no_draw is the twin's: a frame in which nothing is drawn at all.
	{
		name = "numbers_out_of_view",
		commit = "19",
		scenarios = "out_of_view",
		edits = { {
			"\tif transparent and marker.draw then\n",
			"\tif (transparent or not marker.draw) and not marker.hb_no_draw then -- increment 19\n",
		} },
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

-- `text` with every correction of `list` applied in order but the one named `skip` (nil: none) and
-- those that require it; an unknown `skip` or an edit that does not apply exactly once is an error.
function Corrections.apply(t, text, list, skip)
	local apply = mutants(t).apply
	local skipped = skip == nil
	local left_out = {}

	for i = 1, #list do
		local correction = list[i]

		if correction.name == skip or (correction.requires and left_out[correction.requires]) then
			skipped = skipped or correction.name == skip
			left_out[correction.name] = true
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

-- 998ccc2's marker file's text (LF line ends) with every correction of its own but `skip`.
function Corrections.marker_text(t, skip)
	return Corrections.apply(t, mutants(t).text(t, Corrections.MARKER_PATH), Corrections.MARKER_LIST, skip)
end

return Corrections
