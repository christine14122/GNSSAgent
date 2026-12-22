#!/bin/sh
# Generated from tools/service-templates; edit the template, then run sync-services.js.
# PID files are recoverable records, never authority to signal a process.
set -eu
BASE_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
. "$BASE_DIR/service-config.sh"
ACTION=${1:-}
case "$ACTION" in start|stop|restart|status|__wait) ;;
    *) echo "Usage: $0 {start|stop|restart|status}" >&2; exit 2;;
esac
for tool in flock readlink awk mktemp mv nohup grep tr wc chmod sleep; do
    command -v "$tool" >/dev/null 2>&1 || { echo "Required command missing: $tool" >&2; exit 1; }
done
BIN_FILE=$(readlink -f "$BASE_DIR/$BINARY")
PID_FILE="$BASE_DIR/$PID_NAME"
SYSTEMD_PID="$PID_FILE.systemd"
PENDING_FILE="$BASE_DIR/.$SERVICE.waiting"
if [ "$COMPONENT" = CPDC ]; then PENDING_FILE="$BASE_DIR/.cpdc.waiting"; fi
LOG_FILE="$BASE_DIR/$LOG_NAME"
cd "$BASE_DIR"
read -r BOOT_ID < /proc/sys/kernel/random/boot_id
for file in "$PID_FILE" "$SYSTEMD_PID" "$PENDING_FILE" "$PID_FILE.lock"; do
    [ ! -L "$file" ] && { [ ! -e "$file" ] || [ -f "$file" ]; } || {
        echo "Refusing unsafe state file: $file" >&2; exit 4;
    }
done
# Keep the lock inode across stop/restart. Children must not inherit descriptor 9.
exec 9>"$PID_FILE.lock"
if [ "$ACTION" = __wait ]; then
    flock 9
else
    n=0
    until flock -n 9; do
        [ "$n" -lt 5 ] || { echo "$SERVICE control operation already active" >&2; exit 4; }
        sleep 1
        n=$((n+1))
    done
fi

process_info() {
    awk '{sub(/^.*\) /, ""); print $1, $20}' "/proc/$1/stat" 2>/dev/null
}

same_process() {
    current=$(process_info "$1") || return 1
    [ "${current%% *}" != Z ] && [ "${current#* }" = "$2" ] || return 1
    current_exe=$(readlink "/proc/$1/exe" 2>/dev/null) || return 1
    [ "${current_exe% (deleted)}" = "$BIN_FILE" ] || return 1
    current=$(process_info "$1") || return 1
    [ "${current%% *}" != Z ] && [ "${current#* }" = "$2" ]
}

scan_processes() {
    RECORDS=
    for proc in /proc/[0-9]*; do
        p=${proc##*/}
        if exe=$(readlink "$proc/exe" 2>/dev/null); then
            [ "${exe% (deleted)}" = "$BIN_FILE" ] || continue
            info=$(process_info "$p") || continue
            [ "${info%% *}" != Z ] || continue
            token=${info#* }
            case "$token" in ''|*[!0-9]*) return 4;; esac
            same_process "$p" "$token" || continue
            RECORDS="$RECORDS $p:$token"
        elif [ -s "$proc/stat" ] || [ -d "$proc" ]; then
            # An unreadable userspace executable cannot safely be ruled out.
            cmd=$(tr -d '\000' < "$proc/cmdline" 2>/dev/null) || {
                [ ! -d "$proc" ] && continue
                echo "Cannot inspect process $p" >&2; return 4;
            }
            if [ -n "$cmd" ] && [ -d "$proc" ]; then
                echo "Cannot verify executable of process $p" >&2; return 4
            fi
        fi
    done
}

write_pid() {
    tmp=$(mktemp "$PID_FILE.tmp.XXXXXX") || return 1
    if ! { printf '%s %s %s\n' "$1" "$2" "$BOOT_ID" > "$tmp" && mv -f "$tmp" "$PID_FILE"; }; then
        rm -f "$tmp"; return 1
    fi
    # systemd requires a single numeric PID; the main record retains identity data.
    tmp=$(mktemp "$SYSTEMD_PID.tmp.XXXXXX") || return 1
    if ! { printf '%s\n' "$1" > "$tmp" && mv -f "$tmp" "$SYSTEMD_PID"; }; then
        rm -f "$tmp"; return 1
    fi
}

pending_alive() {
    [ -f "$PENDING_FILE" ] || return 1
    read -r wp wt wb wn extra < "$PENDING_FILE" || return 1
    case "$wp:$wt" in *[!0-9:]*|:*|*:|*:*:*) return 1;; esac
    [ "$wp" -gt 1 ] && [ "$wb" = "$BOOT_ID" ] && [ -n "$wn" ] && [ -z "${extra:-}" ] || return 1
    wi=$(process_info "$wp") || return 1
    [ "${wi%% *}" != Z ] && [ "${wi#* }" = "$wt" ]
}

ready() {
    case "$WAIT_KIND" in
        none) return 0;;
        bridge) [ -d /sys/devices/virtual/net/br0/bridge ];;
        mac) [ -s /sys/class/net/eth0/address ];;
        network)
            if command -v ip >/dev/null 2>&1; then
                ip -4 addr show 2>/dev/null | grep 'inet ' | grep -q 'brd '
            elif command -v ifconfig >/dev/null 2>&1; then
                ifconfig 2>/dev/null | grep -q 'Bcast:'
            else
                [ "$1" -ge 10 ]
            fi;;
    esac
}

prepare_start() {
    [ -f "$BIN_FILE" ] || { echo "Missing executable: $BIN_FILE" >&2; return 1; }
    [ -x "$BIN_FILE" ] || chmod +x "$BIN_FILE" || return 1
    [ -x "$BIN_FILE" ] || return 1
    [ -f "$BASE_DIR/launch.sh" ] || { echo 'Missing launch.sh' >&2; return 1; }
    mkdir -p "$(dirname "$LOG_FILE")" || return 1
    [ ! -L "$LOG_FILE" ] && { [ ! -e "$LOG_FILE" ] || [ -f "$LOG_FILE" ]; } || return 4
    # Retain diagnostics but limit the accumulated console log at each start.
    if [ -f "$LOG_FILE" ] && [ "$(wc -c < "$LOG_FILE")" -gt 10485760 ]; then
        mv -f "$LOG_FILE" "$LOG_FILE.bak" || return 1
    fi
}

start_now() {
    scan_processes || return 4
    set -- $RECORDS
    [ "$#" -le 1 ] || { echo "Multiple $SERVICE processes found; stop before restarting" >&2; return 4; }
    if [ "$#" -eq 1 ]; then
        write_pid "${1%:*}" "${1#*:}" || return 1
        echo "$SERVICE already running (pid: ${1%:*}); PID record recovered"
        return 0
    fi
    prepare_start || return $?
    rm -f "$PID_FILE" "$SYSTEMD_PID" || return 1
    if [ "$QUIET_STDOUT" -eq 1 ]; then
        nohup /bin/sh "$BASE_DIR/launch.sh" </dev/null >/dev/null 2>&1 9>&- &
    else
        nohup /bin/sh "$BASE_DIR/launch.sh" </dev/null >>"$LOG_FILE" 2>&1 9>&- &
    fi
    CHILD=$!
    n=0
    while [ "$n" -lt 5 ]; do
        if info=$(process_info "$CHILD"); then
            token=${info#* }
            if same_process "$CHILD" "$token"; then
                write_pid "$CHILD" "$token" || return 1
                sleep 1
                if same_process "$CHILD" "$token"; then
                    echo "$SERVICE started (pid: $CHILD)"
                    return 0
                fi
                break
            fi
            [ "${info%% *}" != Z ] || break
        else
            break
        fi
        sleep 1
        n=$((n+1))
    done
    rm -f "$PID_FILE" "$SYSTEMD_PID"
    echo "$SERVICE failed to remain running; check $LOG_FILE and ../Logs/$COMPONENT" >&2
    return 1
}

start_service() {
    if [ "$COMPONENT" = CPDC ]; then rm -f "$BASE_DIR/.cpdc.pending" || return 1; fi
    scan_processes || return 4
    if [ -n "$RECORDS" ]; then
        rm -f "$PENDING_FILE" || return 1
        start_now
        return $?
    fi
    if ready 0; then
        rm -f "$PENDING_FILE" || return 1
        start_now
        return $?
    fi
    if pending_alive; then echo "$SERVICE waiting for $WAIT_KIND (worker: $wp)"; return 0; fi
    prepare_start || return $?
    read -r nonce < /proc/sys/kernel/random/uuid
    nohup /bin/sh "$BASE_DIR/servicectl.sh" __wait "$nonce" </dev/null >>"$LOG_FILE" 2>&1 9>&- &
    worker=$!
    wi=$(process_info "$worker") || return 1
    tmp=$(mktemp "$PENDING_FILE.tmp.XXXXXX") || return 1
    if ! { printf '%s %s %s %s\n' "$worker" "${wi#* }" "$BOOT_ID" "$nonce" > "$tmp" && mv -f "$tmp" "$PENDING_FILE"; }; then
        rm -f "$tmp"; return 1
    fi
    echo "$SERVICE waiting for $WAIT_KIND (timeout: ${WAIT_SECONDS}s); not running yet"
}

wait_for_ready() {
    request=$1
    count=0
    while :; do
        if ! pending_alive || [ "$wn" != "$request" ] || [ "$wp" != "$$" ]; then return 0; fi
        if ready "$count" || [ "$count" -ge "$WAIT_SECONDS" ]; then
            rm -f "$PENDING_FILE" || return 1
            if [ "$count" -ge "$WAIT_SECONDS" ]; then echo 'Wait timed out; attempting startup'; fi
            start_now
            return $?
        fi
        flock -u 9
        sleep 1
        count=$((count+1))
        flock 9
    done
}

stop_service() {
    rm -f "$PENDING_FILE" || return 1
    if [ "$COMPONENT" = CPDC ]; then rm -f "$BASE_DIR/.cpdc.pending" || return 1; fi
    scan_processes || return 4
    stopping=$RECORDS
    for record in $stopping; do
        p=${record%:*}; token=${record#*:}
        if same_process "$p" "$token"; then
            if ! kill -TERM "$p"; then
                if same_process "$p" "$token"; then return 1; fi
            fi
        fi
    done
    n=0
    while [ "$n" -lt 15 ]; do
        alive=0
        for record in $stopping; do
            if same_process "${record%:*}" "${record#*:}"; then alive=1; fi
        done
        if [ "$alive" -eq 0 ]; then
            scan_processes || return 4
            [ -z "$RECORDS" ] || { echo "$SERVICE restarted outside this controller" >&2; return 1; }
            rm -f "$PID_FILE" "$SYSTEMD_PID"
            echo "$SERVICE stopped"
            return 0
        fi
        sleep 1
        n=$((n+1))
    done
    echo "$SERVICE did not stop within 15 seconds; state retained, no forced kill" >&2
    return 1
}

status_service() {
    scan_processes || return 4
    set -- $RECORDS
    if [ "$#" -eq 1 ]; then echo "$SERVICE running (pid: ${1%:*})"; return 0; fi
    if [ "$#" -gt 1 ]; then echo "Multiple $SERVICE processes:$RECORDS" >&2; return 4; fi
    if pending_alive; then echo "$SERVICE waiting for $WAIT_KIND (worker: $wp)"; return 5; fi
    echo "$SERVICE not running"
    return 3
}

case "$ACTION" in
    start) start_service;;
    stop) stop_service;;
    restart) stop_service && start_service;;
    status) status_service;;
    __wait) [ "$#" -eq 2 ] && wait_for_ready "$2";;
esac
