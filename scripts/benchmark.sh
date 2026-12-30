#!/bin/bash
# prints the memory and idle processor time of a running app, for example: scripts/benchmark.sh Rocket
set -euo pipefail
app="${1:-Flare}"
seconds="${2:-60}"
if ! pid="$(pgrep -x "$app" | head -1)"; then
    echo "$app is not running" >&2
    exit 1
fi
used() {
    ps -o time= -p "$pid" | awk -F: '{ print $1 * 60 + $2 }'
}
before="$(used)"
sleep "$seconds"
after="$(used)"
memory="$(footprint "$pid" | sed -n 's/.*Footprint: \([0-9]* [KMG]B\).*/\1/p')"
awk -v app="$app" -v memory="$memory" -v seconds="$seconds" -v used="$after" -v before="$before" \
    'BEGIN { printf "%s: %s of memory, %.2f s of processor time in %d s\n", app, memory, used - before, seconds }'
