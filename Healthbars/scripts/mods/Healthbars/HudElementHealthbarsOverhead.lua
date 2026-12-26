--- HUD element that draws the healthbars above enemies straight into the HUD, without world markers.
-- It only forwards its calls and the unit_died event to the runtime (HealthbarsRuntime.lua), read at every call.
-- DMF loads the file again for every HUD that creates the element, so it keeps no state.
-- The class is named after the mod because class names are global.

local HudElementBase = require("scripts/ui/hud/elements/hud_element_base")
local UIWorkspaceSettings = require("scripts/settings/ui/ui_workspace_settings")

--- The built-in xpcall, which the game keeps under this name when it replaces the global one with the engine's.
local xpcall = rawget(_G, "_xpcall") or xpcall

--- No widgets, as HealthbarsDraw.lua draws the bars.
local DEFINITIONS = {
	scenegraph_definition = {
		screen = UIWorkspaceSettings.screen,
	},
	widget_definitions = {},
}

local HudElementHealthbarsOverhead = class("HudElementHealthbarsOverhead", "HudElementBase")

--- Tells the UIThrottle mod to leave the element alone. A throttled update would read health and run timers late.
HudElementHealthbarsOverhead._ui_throttle_exempt = true

--- Without these, UIHud skips a render pass per frame that has nothing to draw.
-- class() copies them from the base class whenever this file runs, so clear them after it.
HudElementHealthbarsOverhead.begin_update = nil
HudElementHealthbarsOverhead.end_update = nil

--- Creates the element and attaches it to the runtime.
-- tab: parent HUD
-- number: draw_layer layer the element draws on
-- number: start_scale render scale at creation
function HudElementHealthbarsOverhead:init(parent, draw_layer, start_scale)
	HudElementBase.init(self, parent, draw_layer, start_scale, DEFINITIONS)

	local runtime = get_mod("Healthbars")._hb_runtime

	self._runtime = runtime or false

	if runtime then
		-- Protected too: DMF would drop an element whose init raises, for the rest of the session
		local ok, err = xpcall(runtime.attach, runtime.on_error, self, parent)

		if not ok then
			self._runtime = false
			runtime.fail(self, err)
		end
	end

	-- HudElementBase.destroy unregisters it
	self:_register_event("unit_died", "_on_unit_died")
end

--- Event unit_died: passes a dead unit on to the runtime.
-- param: unit unit that died
function HudElementHealthbarsOverhead:_on_unit_died(unit)
	local runtime = self._runtime

	if runtime then
		runtime.on_unit_died(self, unit)
	end
end

--- Updates the healthbars.
-- UIHud calls update and draw unprotected, so an error would stop the game. Here it only turns the healthbars off
-- until the next HUD.
-- number: dt seconds since the last update
-- number: t HUD time
function HudElementHealthbarsOverhead:update(dt, t)
	local runtime = self._runtime

	if runtime then
		local ok, err = xpcall(runtime.update, runtime.on_error, self, dt, t)

		if not ok then
			self._runtime = false
			runtime.fail(self, err)
		end
	end
end

--- Draws the healthbars, protected like the update.
-- number: dt seconds since the last frame
-- number: t HUD time
-- tab: ui_renderer HUD's renderer
-- tab: render_settings HUD's render settings
function HudElementHealthbarsOverhead:draw(dt, t, ui_renderer, render_settings)
	local runtime = self._runtime

	if runtime then
		-- As HudElementBase.draw does. UIHud restores it after the last element
		render_settings.start_layer = self._draw_layer

		local ok, err = xpcall(runtime.draw, runtime.on_error, self, dt, t, ui_renderer, render_settings)

		if not ok then
			self._runtime = false
			runtime.fail(self, err)
		end
	end
end

--- Detaches the element from the runtime and destroys it.
-- ?tab: ui_renderer HUD's renderer
function HudElementHealthbarsOverhead:destroy(ui_renderer)
	local runtime = self._runtime

	self._runtime = false

	if runtime then
		runtime.detach(self)
	end

	HudElementBase.destroy(self, ui_renderer)
end

return HudElementHealthbarsOverhead
