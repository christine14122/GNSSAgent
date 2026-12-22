#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd -P)
CCU="$ROOT/build/dist/install/CCU"
for script in launch run service-config servicectl start stop; do
    sh -n "$CCU/$script.sh"
done
grep -qx "BINARY='GNSSAgent-CCU'" "$CCU/service-config.sh"
grep -qx "ELF_MACHINE='3e00'" "$CCU/service-config.sh"
grep -qx "PID_NAME='gnssagent.pid'" "$CCU/service-config.sh"
grep -qx 'service_name: GNSSAgent' "$CCU/teds_meta.yaml"
grep -qx 'process_name: "GNSSAgent-CCU"' "$CCU/teds_meta.yaml"
grep -Eq '^[[:space:]]+start: start\.sh$' "$CCU/teds_meta.yaml"
grep -Eq '^[[:space:]]+stop: stop\.sh$' "$CCU/teds_meta.yaml"
for field in 'priority: 130' 'start_priority: 30' 'start_delay_ms: 0' 'enabled: true' \
             '  port: 18023' '  path: /gnssagent/'; do
    grep -Fqx "$field" "$CCU/teds_meta.yaml"
done
echo "PASS: CCU control scripts and Scheduler metadata"

case "${1:-}" in
    '') exit 0 ;;
    --lifecycle) [ "$(uname -s)" = Linux ] || { echo 'Lifecycle test requires Linux' >&2; exit 1; } ;;
    *) echo "Usage: sh $0 [--lifecycle]" >&2; exit 2 ;;
esac

# Use a private executable path for /proc identity checks. No real GNSS or network access.
WORK=$(mktemp -d /tmp/gnssagent-ccu.XXXXXX)
SERVICE="$WORK/GNSSAgent"
mkdir "$SERVICE"
cleanup() {
    if [ -x "$SERVICE/GNSSAgent-CCU" ]; then
        sh "$SERVICE/stop.sh" || return 1
    fi
    rm -f "$SERVICE"/*.sh "$SERVICE/GNSSAgent-CCU" "$SERVICE/gnssagent.pid.lock" \
        "$WORK/Logs/GNSSAgent/gnssagent.log" "$WORK/stub.go"
    rmdir "$WORK/Logs/GNSSAgent" "$WORK/Logs" "$SERVICE" "$WORK" 2>/dev/null || true
}
trap cleanup 0
cp "$CCU"/*.sh "$SERVICE/"
cat > "$WORK/stub.go" <<'EOF'
package main

import (
    "os"
    "time"
)

func main() {
    if len(os.Args) != 3 || os.Args[1] != "--log-file" {
        os.Exit(1)
    }
    if err := os.WriteFile(os.Args[2], []byte("started"), 0600); err != nil {
        panic(err)
    }
    for { time.Sleep(time.Hour) }
}
EOF
GOWORK=off GO111MODULE=off CGO_ENABLED=0 go build -o "$SERVICE/GNSSAgent-CCU" "$WORK/stub.go"
sh "$SERVICE/start.sh"
test -s "$WORK/Logs/GNSSAgent/gnssagent.log"
PID="$SERVICE/gnssagent.pid"
FIRST=$(cat "$PID")
test -n "$FIRST"
sh "$SERVICE/run.sh"
[ "$(cat "$PID")" = "$FIRST" ]
sh "$SERVICE/servicectl.sh" status

# The controller recovers the live process by executable path and start time.
for record in '' "${FIRST%% *} 1 00000000-0000-0000-0000-000000000000" "${FIRST%% *} 1"; do
    printf '%s\n' "$record" > "$PID"
    sh "$SERVICE/start.sh"
    [ "$(cat "$PID")" = "$FIRST" ]
done
rm -f "$PID"
sh "$SERVICE/start.sh"
[ "$(cat "$PID")" = "$FIRST" ]
sh "$SERVICE/servicectl.sh" restart
[ "$(cat "$PID")" != "$FIRST" ]

# A stale record pointing at this shell must never make the shell a stop target.
printf '%s 1\n' "$$" > "$PID"
sh "$SERVICE/stop.sh"
if sh "$SERVICE/servicectl.sh" status; then exit 1; else [ "$?" -eq 3 ]; fi
[ ! -e "$PID" ]
echo "PASS: CCU duplicate start, PID recovery, restart and stop"
