#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd -P)
CCU="$ROOT/build/dist/install/CCU"
for name in start stop; do
    sh -n "$CCU/$name.sh"
    grep -qx "BINARY='GNSSAgent-CCU'" "$CCU/$name.sh"
done
[ "$(find "$CCU" -type f | wc -l)" -eq 3 ]
grep -qx 'service_name: GNSSAgent' "$CCU/teds_meta.yaml"
grep -qx 'process_name: "GNSSAgent-CCU"' "$CCU/teds_meta.yaml"
grep -Eq '^[[:space:]]+start: start\.sh$' "$CCU/teds_meta.yaml"
grep -Eq '^[[:space:]]+stop: stop\.sh$' "$CCU/teds_meta.yaml"
for field in 'priority: 130' 'start_priority: 30' 'start_delay_ms: 0' 'enabled: true' \
             '  port: 18023' '  path: /gnssagent/'; do
    grep -Fqx "$field" "$CCU/teds_meta.yaml"
done

case "${1:-}" in
    '') ;;
    --lifecycle) [ "$(uname -s)" = Linux ] || { echo 'Lifecycle test requires Linux' >&2; exit 1; } ;;
    *) echo "Usage: sh $0 [--lifecycle]" >&2; exit 2 ;;
esac

WORK=$(mktemp -d)
WORK=$(CDPATH= cd -- "$WORK" && pwd -P)
SERVICE="$WORK/GNSS resources"
PROGRAM="$SERVICE/GNSSAgent-CCU"
LOG="$WORK/Logs/GNSSAgent/gnssagent.log"
mkdir "$SERVICE"
cp "$CCU/start.sh" "$CCU/stop.sh" "$SERVICE/"
cleanup() {
    if [ -s "$WORK/stub.go" ] && [ -x "$PROGRAM" ]; then
        sh "$SERVICE/stop.sh" || return 1
    fi
    if [ -d "$LOG" ]; then rmdir "$LOG"; fi
    rm -f "$SERVICE/start.sh" "$SERVICE/stop.sh" "$PROGRAM" "$SERVICE/gnssagent.pid" \
        "$LOG" "$WORK/stub.go"
    rmdir "$WORK/Logs/GNSSAgent" "$WORK/Logs" "$SERVICE" "$WORK" 2>/dev/null || :
}
trap cleanup EXIT
if sh "$SERVICE/start.sh" 2>/dev/null; then echo "Accepted missing program"; exit 1; fi
for name in start stop; do
    if sh "$SERVICE/$name.sh" extra 2>/dev/null; then exit 1; else [ "$?" -eq 2 ]; fi
done

wait_for_log() {
    n=0
    until grep -q "^$1" "$LOG" 2>/dev/null; do
        [ "$n" -lt 50 ] || { echo "Missing log: $1" >&2; exit 1; }
        sleep 0.1
        n=$((n + 1))
    done
}

# A child that exits during initialization is diagnosed by Scheduler after handoff.
cat > "$PROGRAM" <<'EOF'
#!/bin/sh
[ "$#" -eq 2 ] && [ "$1" = --log-file ] || exit 2
printf 'handoff\n' > "$2"
exit 1
EOF
chmod +x "$PROGRAM"
mkdir -p "$LOG"
if sh "$SERVICE/start.sh" 2>/dev/null; then echo "Accepted a directory as log file"; exit 1; fi
rmdir "$LOG"
sh "$SERVICE/start.sh"
wait_for_log handoff
[ ! -e "$SERVICE/gnssagent.pid" ] && [ ! -e "$SERVICE/gnssagent.pid.lock" ] || exit 1
[ ! -e "$SERVICE/gnssagent.pid.systemd" ]
echo "PASS: CCU Scheduler metadata, background launch and --log-file"
[ "${1:-}" = --lifecycle ] || exit 0

# Use a private Linux executable, with no traffic or access to real GNSS hardware.
cat > "$WORK/stub.go" <<'EOF'
package main

import (
    "fmt"
    "os"
    "os/signal"
    "syscall"
)

func main() {
    if len(os.Args) != 3 || os.Args[1] != "--log-file" { os.Exit(1) }
    term := make(chan os.Signal, 1)
    signal.Notify(term, syscall.SIGTERM)
    log, err := os.Create(os.Args[2])
    if err != nil { panic(err) }
    defer log.Close()
    fmt.Fprintln(log, "started", os.Getpid())
    <-term
    fmt.Fprintln(log, "stopped")
}
EOF
GOWORK=off GO111MODULE=off CGO_ENABLED=0 go build -o "$PROGRAM" "$WORK/stub.go"
for mode in normal legacy; do
    : > "$LOG"
    sh "$SERVICE/start.sh"
    wait_for_log started
    pid=$(awk '/^started / {print $2; exit}' "$LOG")
    [ "$(readlink "/proc/$pid/exe")" = "$PROGRAM" ]
    for fd in 0 1 2; do [ "$(readlink "/proc/$pid/fd/$fd")" = /dev/null ]; done
    if [ "$mode" = normal ]; then
        kill -TERM "$pid"
    else
        printf '%s 1\n' "$pid" > "$SERVICE/gnssagent.pid"
        if sh "$SERVICE/stop.sh"; then echo "Accepted stale PID stamp"; exit 1; fi
        printf '%s\n' "$$" > "$SERVICE/gnssagent.pid"
        sh "$SERVICE/stop.sh"
        [ "$(cat "$SERVICE/gnssagent.pid")" = "$$" ]
    fi
    wait_for_log stopped
    sh "$SERVICE/stop.sh"
done
echo "PASS: Scheduler SIGTERM and legacy migration"
