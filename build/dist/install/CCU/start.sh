#!/bin/sh
BASE_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P) || exit 1
[ "$#" -eq 0 ] || { echo 'Usage: start.sh' >&2; exit 2; }
exec /bin/sh "$BASE_DIR/servicectl.sh" start
