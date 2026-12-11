-- Healthbars holds one more reference to each package its .mod file declares, for the whole game
-- session, so a DMF hot reload never unloads one while the HUD still uses its icons (GitHub
-- issue #252, PR #361).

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

return {
	{ "every package the .mod file declares gets one Healthbars reference", function(t)
		local package_manager = new_package_manager(t)
		local persistent = {}
		local declared = declared_packages(t)

		load_healthbars(t, package_manager, persistent)

		t.eq(#package_manager.loads, #declared)

		for i = 1, #declared do
			local name = declared[i]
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

		t.eq(#package_manager.loads, #declared_packages(t))
		t.eq(package_manager.releases, 0)
		t.eq(package_manager:reference_count("packages/ui/views/inventory_background_view/inventory_background_view",
			"Healthbars"), 1)
	end },

	{ "a package the game doesn't know is skipped, and taken once it exists", function(t)
		local package_manager = new_package_manager(t)
		local persistent = {}
		local missing = "packages/ui/views/character_appearance_view/character_appearance_view"

		load_healthbars(t, package_manager, persistent, { [missing] = true })
		t.eq(#package_manager.loads, #declared_packages(t) - 1)
		t.eq(persistent.Healthbars.held_packages[missing], nil)

		load_healthbars(t, package_manager, persistent)
		t.eq(#package_manager.loads, #declared_packages(t))
		t.ok(persistent.Healthbars.held_packages[missing])
	end },
}
