-- The parts of `scripts/settings/buff/buff_settings.lua` (game 1.14.1) that the mod reads.
-- Keywords are an enum there (line 25). This is a subset, each name checked against that line;
-- a keyword the mod starts using must be added here after checking it exists in the game.
return function(env)
	local enum = env.enum

	local keywords = enum(
		"bleeding",
		"burning",
		"electrocuted",
		"electrocuted_arc",
		"electrocuted_arc_ability",
		"electrocuted_arc_grenade",
		"electrocuted_chain_lightning",
		"electrocuted_shock_mine",
		"infinite_holy_debuff",
		"rotten_armor",
		"shock_grenade_shock",
		"toxin",
		"warpfire_burning",
		"weapon_malfunction"
	)

	-- Lines 33-65.
	local group_keywords = enum("allow_action_during_sprint", "arc_lightning_targeting", "chain_lightning_targeting",
		"electrocuted")
	local electrocuted = {
		[keywords.electrocuted_arc_ability] = true,
		[keywords.electrocuted_arc_grenade] = true,
		[keywords.electrocuted_arc] = true,
		[keywords.electrocuted_chain_lightning] = true,
		[keywords.electrocuted_shock_mine] = true,
		[keywords.electrocuted] = true,
	}

	return {
		keywords = keywords,
		group_keywords = group_keywords,
		group_to_keywords = {
			[group_keywords.electrocuted] = electrocuted,
			[group_keywords.chain_lightning_targeting] = electrocuted,
			[group_keywords.arc_lightning_targeting] = electrocuted,
		},
		-- The types of the stats the status indicators read (lines 707-1088; at 799, 800, 822, 881,
		-- 906, 1009, 1079).
		stat_buff_types = {
			damage_taken_modifier = "additive_multiplier",
			damage_taken_multiplier = "multiplicative_multiplier",
			damage_vs_staggered = "additive_multiplier",
			impact_modifier = "additive_multiplier",
			melee_damage_taken_modifier = "additive_multiplier",
			rending_multiplier = "additive_multiplier",
			warp_damage_taken_multiplier = "multiplicative_multiplier",
		},
	}
end
