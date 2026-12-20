-- A stand-in Healthbars for the offline bench's tests (test_compare.lua): Path R's runtime and the
-- renderer switch, whose default is Path R; the session flag "markers" chooses the world markers
-- (Healthbars.lua's mod._renderer once Path R is the default). It registers no HUD element and
-- draws nothing.
local mod = get_mod("Healthbars")

mod._hb_runtime = {
	dev = {},
	dev_snapshot = function(out)
		return out
	end,
}
mod._renderer = mod:persistent_table("dev").renderer == "markers" and "markers" or "r"
