-- Runs bench.lua and writes the DoT and debuff indicators' poll schedule to a file, before every
-- frame (warm-up included): a line "# frame N polls=P" with the status engine's poll count so far
-- (HealthbarsStatus.lua's counters, through the get_status that Path R's runtime hands out: the
-- core's, HealthbarsCore.lua, or on a tree up to 998ccc2 the marker template's), then one line per
-- tracked enemy with a status state, by its game object id:
-- "<id> <timer> <polls> <n> <sig_n>", the state's poll timer (%.17g), its due ticks, its active
-- indicators and its signature's. The world markers' states are their markers' (healthbars_status),
-- Path R's its records' and candidates', whose timer is the poll lane's while the state is in it
-- (HealthbarsRecords.lua's Records.status_timer). Two runs of the same scenario and config with
-- the two renderers poll alike when their states agree enemy for enemy (see README.md).
-- Usage: luajit -joff polls.lua <out file> <game source> <Healthbars folder> [scenario] [config] [frames] [options]
-- The options are bench.lua's (renderer=, schedule=, ...) and go to it as they are.
local out_path = arg[1]
local bench_dir = arg[0]:match("^(.*)[/\\]") or "."

if not out_path or not arg[3] then
	io.stderr:write("usage: luajit -joff polls.lua <out file> <game source> <Healthbars folder> [scenario] [config] [frames] [options]\n")
	os.exit(1)
end

local bench_path = bench_dir .. "/bench.lua"
local bench_args = { [0] = bench_path }

for i = 2, #arg do
	bench_args[i - 1] = arg[i]
end

arg = bench_args
package.path = bench_dir .. "/?.lua;" .. package.path

local N = require("natives")
local out = assert(io.open(out_path, "wb"))
local format, sort = string.format, table.sort
local lines = {}

N.frame_hook = function(frame)
	local mod = get_mod("Healthbars")
	local runtime = mod and mod._hb_runtime
	local status = runtime and runtime.get_status and runtime.get_status()

	out:write(format("# frame %d polls=%d\n", frame, status and status.counters.polls or -1))

	for i = #lines, 1, -1 do
		lines[i] = nil
	end

	local function add(unit, state, timer)
		if state and type(unit) == "table" and unit.go_id then
			lines[#lines + 1] = format("%d %.17g %d %d %d", unit.go_id, timer, state.polls, state.n, state.sig_n)
		end
	end

	local records = runtime and runtime.records

	if records then
		-- Builds before the lane's timer array have no lane_t.
		local lane_t = records.lane_t

		for unit, e in pairs(records.by_unit) do
			local state = e.status or nil

			add(unit, state, state and (lane_t and e.li > 0 and lane_t[e.li] or state.timer))
		end
	end

	local world_markers = mod and mod._world_markers

	for _, marker in ipairs(world_markers and world_markers._markers or {}) do
		local state = marker.healthbars_status

		add(marker.unit, state, state and state.timer)
	end

	sort(lines, function(a, b)
		return tonumber(a:match("^%d+")) < tonumber(b:match("^%d+"))
	end)

	for i = 1, #lines do
		out:write(lines[i], "\n")
	end
end

dofile(bench_path)
out:close()
