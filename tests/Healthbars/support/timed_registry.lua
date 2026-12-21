-- The status registry with Time (s) for Bleed, Burn, Warpfire and Toxin as increment 14 gives them
-- (its design, section 4.1: a drain each; Burn, Warpfire and Toxin with their silent points; Warpfire
-- with a display setting of its own), so the tests could hold a client's rules for every DoT before
-- those options existed. Timed.registry(default) returns a copy of HealthbarsStatus.lua's
-- DEFAULT_REGISTRY changed so; Timed.SETTINGS puts every timed entry in Time (s). Since increment 14
-- offers the options (#159) the registry has them, so the copy equals it, which test_status.lua
-- checks; the tests that take the copy keep their setup.

local Timed = {}

local function copy(value)
	if type(value) ~= "table" then
		return value
	end

	local result = {}

	for k, v in pairs(value) do
		result[k] = copy(v)
	end

	return result
end

function Timed.registry(default)
	local registry = copy(default)
	local by_id = {}

	for _, entry in ipairs(registry) do
		by_id[entry.id] = entry
	end

	for _, id in ipairs({ "bleed", "burn", "toxin" }) do
		by_id[id].text.time = "time"
		by_id[id].time = "drain"
	end

	by_id.burn.silent_at = { flamer_assault = 1 }
	by_id.toxin.silent_at = { neurotoxin_interval_buff3 = 2 }
	by_id.warpfire.mode = { "warpfire_display", "stacks" }
	by_id.warpfire.text = { stacks = "stacks", time = "time", _ = "stacks" }
	by_id.warpfire.time = "drain"
	by_id.warpfire.silent_at = { warp_fire = 1 }

	return registry
end

Timed.SETTINGS = { bleed_display = "time", chordclaw_bleed_display = "time", burn_display = "time",
	phosphor_burn_display = "time", sanctification_display = "time", warpfire_display = "time", toxin_display = "time",
	brittleness_indicator_display = "time", skullcrusher_display = "time", thunderstrike_display = "time",
	empyric_shock_display = "time" }

return Timed
