#!/bin/sh
# 仅供 Scheduler 迁移旧部署。日常停机由 Scheduler 直接向已登记的进程发信号。
set -eu
[ "$#" -eq 0 ] || { echo 'Usage: stop.sh' >&2; exit 2; }
CDPATH= cd -P -- "$(dirname -- "$0")"
BINARY='GNSSAgent-CCU'
PID_FILE='gnssagent.pid'
command -v awk >/dev/null && readlink /proc/self/exe >/dev/null || exit 1

matches() {
    exe=$(readlink "/proc/$1/exe" 2>/dev/null) || return 1
    [ "${exe% (deleted)}" = "$PWD/$BINARY" ]
}
started() {
    awk '{sub(/^.*\) /,""); print $20}' "/proc/$pid/stat" 2>/dev/null
}

# 旧记录可能只有 PID，也可能包含启动时间和 boot ID。只读，绝不单凭 PID 发信号。
pid= stamp= boot=
if [ -f "$PID_FILE" ] && [ ! -L "$PID_FILE" ]; then
    read -r pid stamp boot < "$PID_FILE" || :
fi
case "$pid" in ''|0*|1|*[!0-9]*) pid=;; esac
if [ -z "$pid" ] || ! matches "$pid"; then
    pid= stamp= boot=
    for proc in /proc/[1-9]*; do
        candidate=${proc##*/}
        [ "$candidate" != 1 ] && matches "$candidate" || continue
        [ -z "$pid" ] || { echo "Ambiguous process: $BINARY" >&2; exit 1; }
        pid=$candidate
    done
fi
[ -n "$pid" ] || exit 0
original=$(started) || { matches "$pid" && exit 1; exit 0; }
if [ -z "$original" ] || { [ -n "$stamp" ] && [ "$stamp" != "$original" ]; } ||
   { [ -n "$boot" ] && [ "$boot" != "$(cat /proc/sys/kernel/random/boot_id)" ]; }; then
    echo "Stale process identity for $BINARY" >&2
    exit 1
fi

same_process() {
    matches "$pid" && [ "$(started)" = "$original" ]
}
same_process || exit 0
kill -TERM "$pid" || { same_process && exit 1; exit 0; }
remaining=15
while same_process && [ "$remaining" -gt 0 ]; do
    sleep 1
    remaining=$((remaining - 1))
done
if same_process; then
    kill -KILL "$pid" || { same_process && exit 1; exit 0; }
    sleep 1
    if same_process; then echo "Failed to stop $BINARY" >&2; exit 1; fi
fi
exit 0
