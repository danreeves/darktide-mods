-- Path R's HUD element: draws the enemy healthbars straight into the HUD, without world markers. It
-- is kept thin. Everything it does is in HealthbarsRuntime.lua; the element forwards its init,
-- update, draw, destroy and the unit_died event to the runtime's functions, read at every call.
--
-- DMF loads this file again for every HUD that creates the element [src DMF require.lua:66-70;
-- custom_hud_elements.lua:104-106], so it keeps no state. Its class is named after the mod: class
-- names are global [src class.lua:58-104], so a name another mod used too would share one class
-- table, and DMF refuses a second element of the same name [src custom_hud_elements.lua:99-102].
--
-- Labels in comments: [src F:n] confirmed in the source.

local HudElementBase = require("scripts/ui/hud/elements/hud_element_base")
local UIWorkspaceSettings = require("scripts/settings/ui/ui_workspace_settings")

-- No widgets and no animations: the bars are drawn by HealthbarsDraw.lua.
local DEFINITIONS = {
	scenegraph_definition = {
		screen = UIWorkspaceSettings.screen,
	},
	widget_definitions = {},
}

local HudElementHealthbarsOverhead = class("HudElementHealthbarsOverhead", "HudElementBase")

-- The UIThrottle mod leaves an element with this flag alone; it reads it with normal indexing, so a
-- class field does [src UIThrottle.lua:182-207, 602-606]. The bars are placed in the draw, so they
-- would not lag anyway, but a throttled update would read health and run the timers late.
HudElementHealthbarsOverhead._ui_throttle_exempt = true

-- class() copies the base class's methods into this class on every run of this file [src
-- class.lua:58-104], so these are cleared after it every time. UIHud calls them only when present
-- [src ui_hud.lua:388-396], which saves a UIRenderer.begin_pass and end_pass per frame: the element
-- has no widgets to draw through a pass.
HudElementHealthbarsOverhead.begin_update = nil
HudElementHealthbarsOverhead.end_update = nil

function HudElementHealthbarsOverhead:init(parent, draw_layer, start_scale)
	HudElementBase.init(self, parent, draw_layer, start_scale, DEFINITIONS)

	local runtime = get_mod("Healthbars")._hb_runtime

	self._runtime = runtime or false

	if runtime then
		runtime.attach(self, parent)
	end

	-- HudElementBase.destroy unregisters it [src hud_element_base.lua:262-277, 287-293].
	self:_register_event("unit_died", "_on_unit_died")
end

function HudElementHealthbarsOverhead:_on_unit_died(unit)
	local runtime = self._runtime

	if runtime then
		runtime.on_unit_died(self, unit)
	end
end

function HudElementHealthbarsOverhead:update(dt, t)
	local runtime = self._runtime

	if runtime then
		runtime.update(self, dt, t)
	end
end

function HudElementHealthbarsOverhead:draw(dt, t, ui_renderer, render_settings)
	local runtime = self._runtime

	if runtime then
		-- As HudElementBase.draw does [src hud_element_base.lua:229-230]; UIHud restores it after
		-- the last element [src ui_hud.lua:456].
		render_settings.start_layer = self._draw_layer
		runtime.draw(self, dt, t, ui_renderer, render_settings)
	end
end

function HudElementHealthbarsOverhead:destroy(ui_renderer)
	local runtime = self._runtime

	self._runtime = false

	if runtime then
		runtime.detach(self)
	end

	HudElementBase.destroy(self, ui_renderer)
end

return HudElementHealthbarsOverhead
