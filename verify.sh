#!/bin/sh
set -eu
cd "$(dirname "$0")"
src="${NEMESIS_SOURCE:-../hmg_nemesis/NEMESIS Source}/native"
export PATH="${BUILD_TOOLS:-$PWD/build/android-14}:$PATH"
mkdir -p build
cc -I"$src" tests/package_check.c "$src/zip.c" "$src/ini.c" "$src/meta.c" -lz -o build/package-check
./build/package-check
python3 tests/package_check.py
shasum -a 256 network.socks5-usb.zip usb/packages/network.socks5.zip
