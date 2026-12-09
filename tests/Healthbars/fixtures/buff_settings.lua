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
		stat_buff_types = {},
	}
end
