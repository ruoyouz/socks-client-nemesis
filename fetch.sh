#!/bin/sh
# Local toolchain for Intel macOS. Nothing is installed outside build/.
set -eu
cd "$(dirname "$0")"
mkdir -p build
cd build
fetch() {
    if [ ! -f "$1" ]; then
        curl -fLSs "$2" -o "$1.part"
        mv "$1.part" "$1"
    fi
    echo "$3  $1" | shasum -a 256 -c -
}
fetch hev.tar.xz https://github.com/heiher/hev-socks5-tunnel/releases/download/2.21.0/hev-socks5-tunnel-2.21.0.tar.xz c44024187f71ddcda046e719aae4176db53838601c0b76e92457046ef56c59fc
fetch zig.tar.xz https://ziglang.org/download/0.14.1/zig-x86_64-macos-0.14.1.tar.xz b0f8bdfb9035783db58dd6c19d7dea89892acc3814421853e5752fe4573e5f43
fetch r8.jar https://dl.google.com/dl/android/maven2/com/android/tools/r8/8.13.17/r8-8.13.17.jar d31fd0dc751d48740009cdd9a485126acb1d0d14c59b9f05579479940f4adf74
fetch platform.zip https://dl.google.com/android/repository/android-19_r04.zip 5efc3a3a682c1d49128daddb6716c433edf16e63349f32959b6207524ac04039
fetch tools.zip https://dl.google.com/android/repository/build-tools_r34-macosx.zip 76bf668fe037b1a69197e298ddae5633d4d7f0f41af7ed17e537c80c1ed8a6f3
test -d hev-socks5-tunnel-2.21.0 || tar -xf hev.tar.xz
test -d zig-x86_64-macos-0.14.1 || tar -xf zig.tar.xz
test -f android-4.4.2/android.jar || unzip -qo platform.zip android-4.4.2/android.jar
test -f android-14/aapt || unzip -qo tools.zip
