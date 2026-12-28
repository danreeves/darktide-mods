-- A stand-in for the game's PackageManager (scripts/foundation/managers/package/package_manager.lua,
-- game 1.14.1) with the parts Healthbars uses: every load creates its own record with a new id
-- (lines 25-38, 93), release removes it and errors on an unknown id (202-203), and
-- reference_count counts records by package and reference name (369-384).

local FakePackageManager = {}
FakePackageManager.__index = FakePackageManager

function FakePackageManager.new()
	return setmetatable({ _load_call_data = {}, _current_item = 1, loads = {} }, FakePackageManager)
end

function FakePackageManager:load(package_name, reference_name, callback)
	local id = self._current_item

	self._current_item = id + 1
	self._load_call_data[id] = { id = id, package_name = package_name, reference_name = reference_name }
	self.loads[#self.loads + 1] = { package_name = package_name, reference_name = reference_name }

	return id
end

function FakePackageManager:release(id)
	local item = self._load_call_data[id]

	if not item then
		error("release of unknown package id " .. tostring(id), 2)
	end

	self._load_call_data[id] = nil
end

function FakePackageManager:reference_count(package_name, reference_name)
	local count = 0

	for _, item in pairs(self._load_call_data) do
		if item.package_name == package_name and (reference_name == nil or item.reference_name == reference_name) then
			count = count + 1
		end
	end

	return count
end

return FakePackageManager
