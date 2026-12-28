#!/usr/bin/env bash
# Sends one command to the Healthbars benchmark harness in the running game through LuaExec's
# dt-cli and prints the harness's JSON reply.
#
#   export DTCLI="<game>/mods/LuaExec/bin/dt-cli.exe"
#   tests/Healthbars/bench/hb-bench.sh '{ op = "probe" }'
#
# The argument is a Lua table constructor; it defaults to { op = "status" }.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
command="${1:-}"

if [ -z "$command" ]; then
	command='{ op = "status" }'
fi

if [ -z "${DTCLI:-}" ]; then
	echo "Set DTCLI to LuaExec's dt-cli.exe (<game>/mods/LuaExec/bin/dt-cli.exe)." >&2
	exit 2
fi

{
	printf 'return (function(...)\n'
	cat "$here/hb_bench.lua"
	printf '\nend)(%s)\n' "$command"
} | "$DTCLI" exec --stdin | python -I -c '
import json, sys
reply = json.load(sys.stdin)
if not reply.get("ok"):
    sys.exit("dt-cli: " + str(reply.get("error")))
values = reply.get("result", {}).get("values", [])
value = values[0].get("value") if values else None
print(value if isinstance(value, str) else json.dumps(value))
'
