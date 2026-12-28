-- A few breeds as `scripts/settings/breed/breeds.lua` builds them (game 1.14.1), one per settings
-- group the mod creates, plus a mutator breed and a player breed that the mod skips. Only the
-- fields the mod reads are set; tags are copied from each breed's file.
return {
	-- scripts/settings/breed/breeds/chaos/chaos_poxwalker_breed.lua:60
	chaos_poxwalker = {
		name = "chaos_poxwalker",
		display_name = "loc_breed_display_name_chaos_poxwalker",
		tags = { horde = true, melee = true, minion = true, poxwalker = true },
	},
	-- scripts/settings/breed/breeds/renegade/renegade_vanguard_breed.lua:65
	renegade_vanguard = {
		name = "renegade_vanguard",
		display_name = "loc_breed_display_name_renegade_vanguard",
		tags = { roamer = true, melee = true, vanguard = true, minion = true },
	},
	-- scripts/settings/breed/breeds/renegade/renegade_berzerker_breed.lua:63
	renegade_berzerker = {
		name = "renegade_berzerker",
		display_name = "loc_breed_display_name_renegade_berzerker",
		tags = { elite = true, minion = true, melee = true },
	},
	-- scripts/settings/breed/breeds/chaos/chaos_hound_breed.lua:66
	chaos_hound = {
		name = "chaos_hound",
		display_name = "loc_breed_display_name_chaos_hound",
		tags = { special = true, disabler = true, minion = true },
	},
	-- scripts/settings/breed/breeds/chaos/chaos_beast_of_nurgle_breed.lua:77
	chaos_beast_of_nurgle = {
		name = "chaos_beast_of_nurgle",
		display_name = "loc_breed_display_name_chaos_beast_of_nurgle",
		tags = { monster = true, minion = true },
	},
	-- scripts/settings/breed/breeds/renegade/renegade_captain_breed.lua:73
	renegade_captain = {
		name = "renegade_captain",
		display_name = "loc_breed_display_name_renegade_captain",
		tags = { captain = true, minion = true },
	},
	-- scripts/settings/breed/breeds/cultist/cultist_ritualist_breed.lua:53
	cultist_ritualist = {
		name = "cultist_ritualist",
		display_name = "loc_breed_display_name_cultist_ritualist",
		tags = { ritualist = true, minion = true },
	},
	-- scripts/settings/breed/breeds/chaos/chaos_mutator_daemonhost_breed.lua:67
	chaos_mutator_daemonhost = {
		name = "chaos_mutator_daemonhost",
		display_name = "loc_breed_display_name_chaos_daemonhost",
		tags = { witch = true, monster = true, minion = true, mutator = true },
	},
	-- Player breeds carry no minion tag.
	human = {
		name = "human",
		display_name = "loc_breed_display_name_human",
		tags = {},
	},
}
