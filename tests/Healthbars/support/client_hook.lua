-- A copy of Healthbars.lua's attack-report hook (on_attack_result), which gives a client's damage
-- numbers on the world markers their weak spot and critical colours: for a report with damage on a
-- unit with a marker, the time, the report's weak spot, and the critical hits of one gameplay time
-- OR'd. The game time comes as an argument (the hook reads Managers.time:time("gameplay")), so the
-- twin of test_r_parity.lua can feed the marker's caches with its own clock. test_hooks.lua checks
-- that the real hook and this copy leave the same caches.
return function(mod, attacked_unit, hit_weakspot, damage, is_critical_strike, hit_time)
	if attacked_unit and damage > 0 and mod._custom_marker_units[attacked_unit] then
		local same_frame = mod._last_hit_time[attacked_unit] == hit_time

		mod._last_hit_time[attacked_unit] = hit_time
		mod._last_hit_weakspot[attacked_unit] = hit_weakspot == true
		mod._last_hit_was_critical[attacked_unit] =
			same_frame and mod._last_hit_was_critical[attacked_unit] == true or is_critical_strike == true
	end
end
