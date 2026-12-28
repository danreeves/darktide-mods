-- What a boss bar's indicator widget has since issue 158 that the frozen files' widgets have not
-- (HealthbarsCore.lua's create_vanilla_boss_indicator_definition, HealthbarsLayout.lua's place_boss_edge
-- and set_boss_outline): one pass that draws the dark edge of Sanctification's icon, and one that draws the
-- soft shadows or dark edges of the setting Outlined numbers. The comparisons with the oracles check both
-- here and compare the rest without them.

local BossAdditions = {}

-- The icon with the edge (Healthbars.lua's mod.textures.sanctification).
BossAdditions.WREATH = "content/ui/materials/hud/interactions/icons/penances"

local EDGE = "healthbars_icon_edge"
local OUTLINE = "healthbars_number_outline"
local CONTENT = { healthbars_draw_edge = true, healthbars_edge_icon = true, healthbars_edge_slot = true,
	healthbars_draw_outline = true, healthbars_outline = true }
local VIEWS = setmetatable({}, { __mode = "k" })

-- `current` (a definition, or a widget made from one) without the additions: its own content, styles and
-- passes in new tables. A definition or widget without them (the oracle's) is returned as it is.
function BossAdditions.without(current)
	if current.content.healthbars_draw_edge == nil then
		return current
	end

	local view = VIEWS[current]

	if not view then
		local style, passes = {}, {}

		for id, value in pairs(current.style) do
			if id ~= EDGE and id ~= OUTLINE then
				style[id] = value
			end
		end

		for _, pass in ipairs(current.passes) do
			if pass.style_id ~= EDGE and pass.style_id ~= OUTLINE then
				passes[#passes + 1] = pass
			end
		end

		view = { style = style, passes = passes, scenegraph_id = current.scenegraph_id }
		VIEWS[current] = view
	end

	local content = {}

	for key, value in pairs(current.content) do
		if not CONTENT[key] then
			content[key] = value
		end
	end

	view.content, view.visible, view.alpha_multiplier = content, current.visible, current.alpha_multiplier

	return view
end

-- What is wrong with a definition's additions, or nil: the last two passes are the edge's and the numbers',
-- over 25 x 25, the edge one layer under the icons at slot 1, the numbers' in the middle of the node at the
-- icons' layer; both black, and neither draws anything yet.
function BossAdditions.definition_problem(definition)
	local content, passes, style = definition.content, definition.passes, definition.style
	local icon = style.boss_status_icon_1

	for k, id in ipairs({ EDGE, OUTLINE }) do
		local pass, own = passes[32 + k], style[id]
		local value_id = k == 1 and "healthbars_draw_edge" or "healthbars_draw_outline"
		local x, y, z = icon.offset[1], icon.offset[2], icon.offset[3] - 1

		if k == 2 then
			x, y, z = 0, 0, icon.offset[3]
		end

		if not pass or pass.pass_type ~= "logic" or pass.style_id ~= id or pass.value_id ~= value_id or
			type(content[value_id]) ~= "function" then
			return "pass " .. 32 + k .. " is not " .. id
		elseif own.offset[1] ~= x or own.offset[2] ~= y or own.offset[3] ~= z or own.size[1] ~= 25 or
			own.size[2] ~= 25 or own.vertical_alignment ~= "center" or own.horizontal_alignment ~= "center" then
			return id .. "'s place"
		elseif own.color[1] ~= (k == 1 and 0 or 255) or own.color[2] ~= 0 or own.color[3] ~= 0 or own.color[4] ~= 0 then
			return id .. "'s colour"
		elseif pass.visibility_function(content, own) then
			return id .. " is drawn before any write"
		end
	end

	return #passes ~= 34 and #passes .. " passes" or nil
end

-- What is wrong with a written widget's edge, or nil: under the slot that shows Sanctification's icon, its
-- place, size, alpha and material, black, drawn when that icon is; without one, nothing drawn. The second
-- result is whether the edge is drawn.
function BossAdditions.edge_problem(widget)
	local content, style = widget.content, widget.style
	local edge = style[EDGE]
	local slot

	for i = 1, 16 do
		if content["boss_status_icon_" .. i] == BossAdditions.WREATH then
			slot = i
		end
	end

	-- A widget without styles, or made before the edge.
	if not edge then
		return content.healthbars_edge_icon ~= nil and "an edge without its pass" or nil, false
	end

	local pass = widget.passes[33]
	local drawn = pass.visibility_function(content, edge)

	if content.healthbars_edge_icon ~= (slot and BossAdditions.WREATH or nil) then
		return "edge icon " .. tostring(content.healthbars_edge_icon) .. " for slot " .. tostring(slot), drawn
	elseif edge.color[2] ~= 0 or edge.color[3] ~= 0 or edge.color[4] ~= 0 then
		return "the edge is not black", drawn
	elseif not slot then
		return (edge.color[1] ~= 0 or drawn) and "an edge without its icon" or nil, drawn
	end

	local icon = style["boss_status_icon_" .. slot]

	if edge.offset[1] ~= icon.offset[1] or edge.offset[2] ~= icon.offset[2] or edge.offset[3] ~= icon.offset[3] - 1 or
		edge.size[1] ~= icon.size[1] or edge.size[2] ~= icon.size[2] then
		return "the edge is not under slot " .. slot, drawn
	elseif content.healthbars_edge_slot ~= slot then
		return "the edge's slot " .. tostring(content.healthbars_edge_slot) .. " for " .. slot, drawn
	elseif edge.color[1] ~= icon.color[1] then
		return "the edge's alpha", drawn
	elseif drawn ~= (content.healthbars_indicator_active == true) then
		return "the edge drawn: " .. tostring(drawn), drawn
	end

	return nil, drawn
end

return BossAdditions
