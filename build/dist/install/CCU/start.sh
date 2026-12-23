#!/bin/sh
set -eu
[ "$#" -eq 0 ] || { echo 'Usage: start.sh' >&2; exit 2; }
CDPATH= cd -P -- "$(dirname -- "$0")"
BINARY='GNSSAgent-CCU'
if [ ! -f "$BINARY" ] || [ -L "$BINARY" ]; then
    echo "Missing or invalid executable: $PWD/$BINARY" >&2
    exit 1
fi
[ -x "$BINARY" ] || chmod +x "$BINARY"

command -v nohup >/dev/null || exit 1
LOG_DIR="$PWD/../Logs/GNSSAgent"
LOG_FILE="$LOG_DIR/gnssagent.log"
mkdir -p "$LOG_DIR"
if [ ! -w "$LOG_DIR" ] || [ -L "$LOG_FILE" ] ||
   { [ -e "$LOG_FILE" ] && { [ ! -f "$LOG_FILE" ] || [ ! -w "$LOG_FILE" ]; }; }; then
    echo "Invalid or unwritable log file: $LOG_FILE" >&2
    exit 1
fi

# Scheduler 等脚本退出后再核对进程。后台程序不能持有调度器的输出管道。
exec </dev/null >/dev/null 2>&1
nohup "./$BINARY" --log-file "$LOG_FILE" &
exit 0
