#!/bin/sh
set -eu
cd "$(dirname "$0")"
zig="${ZIG:-$PWD/build/zig-x86_64-macos-0.14.1/zig}"
export ZIG_GLOBAL_CACHE_DIR="$PWD/build/zig-cache"
cc="$zig cc -target arm-linux-musleabi -mcpu=cortex_a9 -Os"
src=build/hev-socks5-tunnel-2.21.0
mkdir -p package/bin
gmake -C "$src" -j4 static CC="$cc" PP="$cc -E" AR="$zig ar" CFLAGS="-Wno-error -Os"
"$zig" cc -target arm-linux-musleabi -mcpu=cortex_a9 -static -Os -s \
   -I"$src/src" -x c native/tunnel.c.in -x none "$src/bin/libhev-socks5-tunnel.a" \
   "$src/third-part/yaml/bin/libyaml.a" "$src/third-part/lwip/bin/liblwip.a" \
   "$src/third-part/hev-task-system/bin/libhev-task-system.a" -o package/bin/tunnel
