local mod = get_mod("ChatBlock")

return {
	name = mod:localize("mod_name"),
	description = mod:localize("mod_description"),
	is_togglable = true,
	options = {
		widgets = {
			{
				setting_id = "auto_melee_swap",
				type = "checkbox",
				default_value = false,
				sub_widgets = {
					{
						setting_id = "auto_melee_swap_wait_for_reload",
						type = "checkbox",
						default_value = false,
						tooltip = "auto_melee_swap_wait_for_reload_tooltip",
					},
					{
						setting_id = "auto_melee_swap_missions_only",
						type = "checkbox",
						default_value = false,
						tooltip = "auto_melee_swap_missions_only_tooltip",
					},
				},
			},
		},
	},
}
