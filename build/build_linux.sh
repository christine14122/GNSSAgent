#!/bin/sh
set -eu
[ "$#" -eq 0 ] || { echo 'Usage: build_linux.sh' >&2; exit 2; }
CDPATH= cd -P -- "$(dirname -- "$0")/.."

# 优先使用原 CCU 构建链。精简构建机和 Git Bash 也可直接使用本机 Go。
if command -v make >/dev/null 2>&1; then
    exec make -f build/make/makefile_CCU
fi
if command -v go >/dev/null 2>&1; then
    compiler=go
elif [ -x /opt/go/bin/go ] && [ -f /opt/go/src/errors/errors.go ]; then
    compiler=/opt/go/bin/go
else
    echo 'Install Go or use the CCU Makefile with the bundled toolchain.' >&2
    exit 1
fi
sh build/ccu_package.sh prepare
GOTOOLCHAIN=local CGO_ENABLED=0 GOOS=linux GOARCH=amd64 "$compiler" build \
    -trimpath -buildvcs=false -ldflags "-s -w -X gnssagent/internal/buildinfo.Target=ccu" \
    -o bin/linux_x64/GNSSAgent-CCU ./cmd/gnssagent
sh build/ccu_package.sh finish
echo 'Built bin/linux_x64/GNSSAgent-CCU'
