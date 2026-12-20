-- A stand-in Healthbars for the offline bench's tests (test_compare.lua): Path R's runtime and no
-- renderer switch (no mod._renderer), as Healthbars has from R4 on. It registers no HUD element and
-- draws nothing: bench.lua tells the renderer that draws from what the mod holds after its load.
local mod = get_mod("Healthbars")

mod._hb_runtime = {
	dev = {},
	dev_snapshot = function(out)
		return out
	end,
}
