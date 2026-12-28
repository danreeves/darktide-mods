-- Healthbars holds one more reference to each package its .mod file declares, for the whole game
-- session, so a DMF hot reload never unloads one while the HUD still uses its icons (GitHub
-- issue #252, PR #361), one to the world markers' package, the only one with Sanctification's icon
-- (increment 13), and one to the compass's, the only one with the soft shadow of Outlined numbers (increment
-- 16) and the digits and Greek letters of the boss numbers (#370), which the .mod file does not declare.

local MOD_DIR = "Healthbars/scripts/mods/Healthbars/"

local function new_package_manager(t)
	local package_manager = dofile(t.root .. "tests/Healthbars/support/fake_package_manager.lua").new()
	local release = package_manager.release

	package_manager.releases = 0
	package_manager.release = function(self, id)
		self.releases = self.releases + 1

		return release(self, id)
	end

	return package_manager
end

-- Loads Healthbars once into a game whose package manager and persistent tables outlive it, as a
-- start or a DMF hot reload does.
local function load_healthbars(t, package_manager, persistent, missing_resources)
	local env = t.Env.new({
		package_manager = package_manager,
		persistent = persistent,
		missing_resources = missing_resources,
	})

	env.mod._localization = env:load(MOD_DIR .. "Healthbars_localization.lua")
	env:load(MOD_DIR .. "Healthbars.lua")

	return env
end

local function declared_packages(t)
	return t.Env.new():load("Healthbars/Healthbars.mod").packages
end

-- Held by Healthbars alone: Sanctification's icon, content/ui/materials/hud/interactions/icons/penances.
local WORLD_MARKERS = "packages/ui/hud/world_markers/world_markers"

-- The soft shadow's texture, content/ui/materials/masks/gradient_radial.
local COMPASS = "packages/ui/hud/player_compass/player_compass"

-- Every package Healthbars holds: the declared ones, then the world markers' and the compass's.
local function held_packages(t)
	local list = declared_packages(t)

	list[#list + 1] = WORLD_MARKERS
	list[#list + 1] = COMPASS

	return list
end

return {
	{ "every package the .mod file declares gets one Healthbars reference", function(t)
		local package_manager = new_package_manager(t)
		local persistent = {}
		local declared = held_packages(t)

		load_healthbars(t, package_manager, persistent)

		t.eq(#declared, 6, "the .mod file's four, the world markers' and the compass's")
		t.eq(#package_manager.loads, #declared)

		for i = 1, #declared do
			local name = declared[i]

			t.eq(package_manager.loads[i].package_name, name, "loaded in order")
			local id = persistent.Healthbars.held_packages[name]

			t.ok(id, "no reference kept for " .. name)
			t.eq(package_manager._load_call_data[id].package_name, name)
			t.eq(package_manager._load_call_data[id].reference_name, "Healthbars")
		end
	end },

	{ "a reload takes no second reference and releases none", function(t)
		local package_manager = new_package_manager(t)
		local persistent = {}

		for _ = 1, 3 do
			load_healthbars(t, package_manager, persistent)
		end

		t.eq(#package_manager.loads, #held_packages(t))
		t.eq(package_manager.releases, 0)
		t.eq(package_manager:reference_count("packages/ui/views/inventory_background_view/inventory_background_view",
			"Healthbars"), 1)
		t.eq(package_manager:reference_count(WORLD_MARKERS, "Healthbars"), 1)
	end },

	{ "a reload over the references of a Healthbars before increment 13 takes only the world markers' and the compass's", function(t)
		local package_manager = new_package_manager(t)
		local declared = declared_packages(t)
		local held = {}

		for i = 1, #declared do
			held[declared[i]] = package_manager:load(declared[i], "Healthbars")
		end

		local persistent = { Healthbars = { held_packages = held } }
		local before = #package_manager.loads

		load_healthbars(t, package_manager, persistent)
		t.eq(#package_manager.loads, before + 2, "two loads")

		for i, name in ipairs({ WORLD_MARKERS, COMPASS }) do
			t.eq(package_manager.loads[before + i].package_name, name)
			t.eq(package_manager.loads[before + i].reference_name, "Healthbars")
			t.ok(held[name], "kept in the persistent table")
		end

		t.eq(package_manager.releases, 0)

		for i = 1, #declared do
			t.eq(package_manager:reference_count(declared[i], "Healthbars"), 1, declared[i])
		end
	end },

	{ "a package the game doesn't know is skipped, and taken once it exists", function(t)
		local package_manager = new_package_manager(t)
		local persistent = {}
		local missing = "packages/ui/views/character_appearance_view/character_appearance_view"

		load_healthbars(t, package_manager, persistent, { [missing] = true })
		t.eq(#package_manager.loads, #held_packages(t) - 1)
		t.eq(persistent.Healthbars.held_packages[missing], nil)

		load_healthbars(t, package_manager, persistent)
		t.eq(#package_manager.loads, #held_packages(t))
		t.ok(persistent.Healthbars.held_packages[missing])
	end },

	{ "Sanctification's icon is the Penances wreath, from a package Healthbars holds", function(t)
		local package_manager = new_package_manager(t)
		local env = load_healthbars(t, package_manager, {})
		local textures = env.mod.textures
		local icon = "content/ui/materials/hud/interactions/icons/penances"
		local packages = dofile(t.root .. "tests/Healthbars/fixtures/icon_packages.lua")
		local loaded = {}

		t.eq(textures.sanctification, icon)

		for id, texture in pairs(textures) do
			if id ~= "sanctification" then
				t.ok(texture ~= icon, id .. " has Sanctification's icon")
			end
		end

		for i = 1, #package_manager.loads do
			loaded[package_manager.loads[i].package_name] = true
		end

		t.eq(packages[icon], WORLD_MARKERS)

		for texture, package_name in pairs(packages) do
			t.ok(loaded[package_name], texture .. ": " .. package_name .. " is not held")
		end

		-- The game draws it, under this name.
		local source = t.Env.game_source()

		if source then
			local file = assert(io.open(source .. "scripts/settings/interaction/interaction_templates.lua", "rb"))
			local text = file:read("*a")

			file:close()
			t.ok(text:find('"' .. icon .. '"', 1, true), "not in the game's interaction templates")
		end
	end },
}
