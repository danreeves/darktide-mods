-- One marker driven through real update frames: health, kill damage and the DPS clock.

local function driver(t, options)
	return dofile(t.root .. "tests/Healthbars/support/marker_driver.lua").new(t, options)
end

return {
	{ "a kill counts the unit's own max health, not the breed's base value", function(t)
		local d = driver(t, { max_health = 1500, breed_health = 1000 })

		d:update(0.1)
		d:damage(200)
		d:update(0.1)
		t.eq(d.content.damage_taken, 200)

		d:kill()
		d:update(0.1)
		t.eq(d.content.damage_taken, 1500)
	end },

	{ "the unit's max health is read once", function(t)
		local d = driver(t, { max_health = 1500 })

		d:frames(10, 0.1)
		t.eq(d.health.max_reads, 1)
	end },

	{ "the DPS report spans first damage to death, also while the marker isn't updated", function(t)
		local d = driver(t, { features = { show_dps = true }, settings = { show_dps = true } })

		d.marker.draw = false
		d:update(0.1)
		d:damage(100)
		d:update(0.1)
		d:frames(4, 0.1)
		d:skip(5)
		d:kill()
		d:update(0.1)
		t.near(d.content.damage_has_started_timer, 0.1 + 0.4 + 5 + 0.1, 1e-9)

		d:frames(5, 0.1)
		t.near(d.content.damage_has_started_timer, 5.6, 1e-9)
	end },

	{ "a fresh enemy damaged before its first update starts from that damage", function(t)
		local d = driver(t)

		d:damage(600)
		d:update(0.1)
		t.eq(d.content.damage_taken, 600)
		t.eq(d.content.damage_taken_at_enter, 600)
		t.eq(d.content.damage_has_started, nil)

		d:damage(50)
		d:update(0.1)
		t.eq(d.content.damage_taken, 650)
		t.eq(d.content.damage_has_started, true)
	end },

	{ "a marker created for a damaged enemy keeps its own max health even if it dies first", function(t)
		local d = driver(t, { damage = 1200, max_health = 1500, breed_health = 1000 })

		d:kill()
		d:update(0.1)
		t.eq(d.content.damage_taken, 1500)
	end },

	{ "health is read with one getter call per frame, with the game's own fraction and cap", function(t)
		local d = driver(t, { max_health = 1000 })

		d:update(0.1)

		for _, damage in ipairs({ 250, 500, 1400 }) do
			d.health.damage = damage
			d:update(0.1)
			t.eq(d.content.damage_taken, math.min(1000, damage))
			t.near(d.marker.bar_logic.fraction, math.max(0, 1 - damage / 1000), 1e-12)
		end

		t.eq(d.health.reads.damage_taken, 4)
		t.eq(d.health.reads.current_health_percent, 0)
		t.eq(d.health.reads.total_damage_taken, 0)
	end },

	{ "a marker created for a damaged enemy starts from that damage", function(t)
		local d = driver(t, { damage = 400 })

		t.eq(d.content.damage_taken, 400)
		t.eq(d.content.damage_taken_at_enter, 400)

		d:update(0.1)
		t.eq(d.content.damage_taken, 400)
		t.eq(d.content.damage_has_started, nil)
	end },
}
