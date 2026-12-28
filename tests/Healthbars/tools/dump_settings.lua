-- Prints every setting the options define (id, widget type, default, dropdown values, numeric
-- range) as a Lua fixture, using the test breeds. Run it on a released version and save the
-- output, so test_settings.lua can check that later versions keep those settings:
--
--   luajit tests/Healthbars/tools/dump_settings.lua "Healthbars 26.10.24" > tests/Healthbars/fixtures/settings_26_10_24.lua

if jit then
	jit.off()
end

local ROOT = (arg and arg[0] or ""):gsub("[/\\]?tests[/\\]Healthbars[/\\]tools[/\\]dump_settings%.lua$", "")
ROOT = ROOT == "" and "" or ROOT .. "/"

local Env = dofile(ROOT .. "tests/Healthbars/support/env.lua")
local Settings = dofile(ROOT .. "tests/Healthbars/support/settings.lua")

Env.root = ROOT

local version = arg and arg[1] or "the current version"
local data = Settings.load(Env)

io.write(Settings.to_lua(Settings.describe(data),
	"-- The settings of " .. version .. " with the test breeds, written by tests/Healthbars/tools/dump_settings.lua."))
