-- A stand-in Healthbars for the offline bench's tests (test_compare.lua): Path R's runtime and a
-- renderer switch that ignores the session flag and always chooses the world markers, so that a
-- renderer named by renderer= can differ from the one the tree draws with. No Healthbars build
-- does this: where Healthbars has the switch (mod._renderer), it follows the flag both ways. The
-- stand-in reaches the bench's refusal of that case. It registers no HUD element and draws nothing.
local mod = get_mod("Healthbars")

mod._hb_runtime = {
	dev = {},
	dev_snapshot = function(out)
		return out
	end,
}
mod._renderer = "markers"
