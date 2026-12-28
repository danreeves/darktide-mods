-- Path R's slot cache (HealthbarsLayout.lua's Layout.write_overhead) against a world-marker widget
-- the template's slot writer (Layout.apply_overhead) wrote: for test_layout.lua and the twin of
-- test_r_parity.lua.

local OverheadCache = {}

-- The icon with a dark edge (Healthbars.lua's mod.textures.sanctification), which the cache names
-- (its `edge`) and the widget, as the frozen marker file has it, has not.
local WREATH = "content/ui/materials/hud/interactions/icons/penances"

-- Bit for bit: -0 is not 0.
local function same_number(a, b)
	return a == b and (a ~= 0 or 1 / a == 1 / b)
end

-- What Layout.write_overhead put into a slot cache (Path R's, a renderer without widgets) against
-- what Layout.apply_overhead wrote into the widget: the cache's slots in ascending slot order, each
-- drawing something, with what the widget's passes for that slot draw (the icon, its colour and
-- place; the text, its font size, alignment, colour and place, in the 25 x 25 box, or with wx in the
-- one of 29 x 25 at that place; ty for the status yellow), bit for bit, and every slot not in the cache drawing nothing in the widget (no
-- icon and an empty text). The cache's counts of icons, texts and their characters too. A cache of
-- false is one never written with an indicator: the widget draws no slot. The warning before an effect's
-- end (`warn`, #160), which the widget has not, is only checked to be a time or false in every record.
function OverheadCache.differs(widget, cache, Layout)
	local content, style = widget.content, widget.style
	local icon_ids, text_ids = Layout.ICON_IDS, Layout.TEXT_IDS
	local by_slot, last = {}, 0
	local n = cache and cache.n or 0
	local edge = false

	if cache and (cache.made < n or cache.made > 14) then
		return "slot records made: " .. cache.made .. " for " .. n
	end

	for j = 1, n do
		local s = cache.slots[j]

		if s.slot <= last then
			return "slot record " .. j .. " out of slot order"
		elseif not s.mat and not s.txt then
			return "slot record " .. j .. " draws nothing"
		elseif s.warn ~= false and type(s.warn) ~= "number" then
			return "slot record " .. j .. "'s warning is " .. tostring(s.warn)
		end

		last = s.slot
		by_slot[s.slot] = s

		if s.mat == WREATH then
			edge = j
		end
	end

	if cache and cache.edge ~= edge then
		return "edge " .. tostring(cache.edge) .. " vs " .. tostring(edge)
	end

	local ni, nt, gl = 0, 0, 0

	for slot = 1, Layout.SLOTS do
		local icon_id, text_id = icon_ids[slot], text_ids[slot]
		local icon, text = content[icon_id], content[text_id]
		local s = by_slot[slot]
		local where = "slot " .. slot .. " "

		if not s then
			if icon ~= nil or text ~= "" then
				return where .. "is not in the cache, the widget has " .. tostring(icon) .. " " .. tostring(text)
			end
		elseif (s.mat or nil) ~= icon then
			return where .. "icon " .. tostring(s.mat) .. " vs " .. tostring(icon)
		elseif (s.txt or "") ~= text then
			return where .. "text " .. tostring(s.txt) .. " vs " .. tostring(text)
		else
			local icon_style, text_style = style[icon_id], style[text_id]

			if s.mat then
				local c = icon_style.color

				ni = ni + 1

				if not (s.ia == c[1] and s.ir == c[2] and s.ig == c[3] and s.ib == c[4]) then
					return where .. "icon colour"
				elseif not (same_number(s.x, icon_style.offset[1]) and same_number(s.y, icon_style.offset[2])) then
					return where .. "icon offset"
				end
			end

			if s.txt then
				local c = text_style.text_color
				local h = s.cen and "center" or "right"
				local v = s.cen and "center" or "bottom"

				nt = nt + 1
				gl = gl + #s.txt

				if s.fs ~= text_style.font_size then
					return where .. "font size " .. s.fs .. " vs " .. tostring(text_style.font_size)
				elseif text_style.text_horizontal_alignment ~= h or text_style.text_vertical_alignment ~= v then
					return where .. "alignment"
				elseif text_style.size[1] ~= (s.wx and 29 or 25) or text_style.size[2] ~= 25 then
					return where .. "text box " .. text_style.size[1] .. " with wx " .. tostring(s.wx)
				elseif not (s.ta == c[1] and s.tr == c[2] and s.tg == c[3] and s.tb == c[4]) then
					return where .. "text colour"
				elseif s.ty ~= (c[1] == 255 and c[2] == 255 and c[3] == 255 and c[4] == 0) then
					return where .. "yellow flag"
				elseif not (same_number(s.wx or s.x, text_style.offset[1]) and same_number(s.y, text_style.offset[2])) then
					return where .. "text offset"
				end
			end
		end
	end

	if cache and (ni ~= cache.ni or nt ~= cache.nt or gl ~= cache.gl) then
		return string.format("counts %d %d %d vs the widget's %d %d %d", cache.ni, cache.nt, cache.gl, ni, nt, gl)
	end

	return nil
end

return OverheadCache
