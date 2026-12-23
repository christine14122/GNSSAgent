#!/bin/sh
# CCU 独占 bin/linux_x64；其他设备仍共用 release。
set -eu
CDPATH= cd -P -- "$(dirname -- "$0")/.."
root=$(pwd -P)
out=bin/linux_x64
src=build/dist/install/CCU
[ "$#" -eq 1 ] || exit 2
case "$1" in
    prepare|finish)
        for script in start.sh stop.sh; do
            if [ ! -f "$src/$script" ] || [ -L "$src/$script" ]; then
                echo "Missing or invalid CCU script: $src/$script" >&2
                exit 1
            fi
        done ;;
    clean) ;;
    *) echo "Usage: $0 prepare|finish|clean" >&2; exit 2 ;;
esac
if [ -L bin ] || [ -L "$out" ]; then
    echo "Refusing linked CCU output: $out" >&2
    exit 1
fi
if [ "$1" = prepare ]; then
    mkdir -p "$out"
elif [ "$1" = clean ] && [ ! -d "$out" ]; then
    exit 0
fi
CDPATH= cd -P -- "$out"
[ "$(pwd -P)" = "$root/$out" ] || exit 1
case "$1" in
    prepare)
        find -P . -xdev -mindepth 1 ! \( -path './.gitkeep' -type f -size 0c \) -delete ;;
    finish)
        [ -f GNSSAgent-CCU ] && [ ! -L GNSSAgent-CCU ] || { echo 'Missing CCU executable' >&2; exit 1; }
        cp "$root/$src/start.sh" "$root/$src/stop.sh" .
        chmod +x GNSSAgent-CCU start.sh stop.sh ;;
    clean)
        rm -f GNSSAgent-CCU start.sh stop.sh ;;
esac
