#!/bin/sh
# Internal foreground launcher: servicectl.sh owns locking and PID records.
set -eu
BASE_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
. "$BASE_DIR/service-config.sh"
cd "$BASE_DIR"
if [ "$LOAD_ENV" -eq 1 ] && [ -f .env ]; then
    set -a
    . ./.env
    set +a
fi
case "$COMPONENT" in
    DTS|FSS) mkdir -p logs data;;
    GS)
        export TMPDIR="${RTSP_MP4_TMPDIR:-$BASE_DIR/tmp}"
        mkdir -p "$TMPDIR"
        export LD_LIBRARY_PATH="$BASE_DIR/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
        export PATH="$BASE_DIR/bin:$PATH";;
    TNCS)
        BRIDGE=/sys/devices/virtual/net/br0/bridge
        if [ -d "$BRIDGE" ]; then
            if ! printf '0\n' > "$BRIDGE/multicast_snooping"; then
                echo 'Warning: failed to disable br0 IGMP snooping' >&2
            fi
        fi;;
esac
case "$COMPONENT" in
    GNSSAgent)
        mkdir -p "$BASE_DIR/../Logs/GNSSAgent"
        exec "$BASE_DIR/$BINARY" --log-file "$BASE_DIR/../Logs/GNSSAgent/gnssagent.log";;
    DHCP)
        [ -f "$BASE_DIR/dhcp.json" ] || { echo 'Missing dhcp.json' >&2; exit 1; }
        mkdir -p "$BASE_DIR/../Logs/DHCP"
        exec "$BASE_DIR/$BINARY" -config "$BASE_DIR/dhcp.json" -log "$BASE_DIR/../Logs/DHCP/dhcp.log";;
    *) exec "$BASE_DIR/$BINARY";;
esac
