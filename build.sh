#!/bin/sh
set -eu
cd "$(dirname "$0")"
out=${PACKAGE_OUT:-out}

case "$(uname -s)-$(uname -m)" in
    Linux-x86_64)
        host=x86_64-linux
        sdk=linux
        zig_sha=24aeeec8af16c381934a6cd7d95c807a8cb2cf7df9fa40d359aa884195c4716c
        tools_sha=e858c4b60069d0431051b225d384413b1643e1289b00a4825aed347f25bd510f
        ;;
    Darwin-x86_64)
        host=x86_64-macos
        sdk=macosx
        zig_sha=b0f8bdfb9035783db58dd6c19d7dea89892acc3814421853e5752fe4573e5f43
        tools_sha=76bf668fe037b1a69197e298ddae5633d4d7f0f41af7ed17e537c80c1ed8a6f3
        ;;
    *) echo "Supported build hosts: x86-64 Linux and Intel macOS" >&2; exit 1 ;;
esac

tools=${BUILD_TOOLS:-"$PWD/build/android-14"}
jar=${ANDROID_JAR:-"$PWD/build/android-4.4.2/android.jar"}
src=build/hev-socks5-tunnel-2.21.0
zig_dir="$PWD/build/zig-$host-0.14.1"
zig=${ZIG:-"$zig_dir/zig"}

# On macOS, javac can be a stub even when an IDE includes a working JDK.
if [ -z "${JAVA_HOME:-}" ] && ! javac -version >/dev/null 2>&1; then
    for jdk in "/Applications/Android Studio.app" "/Applications/IntelliJ IDEA.app" /Applications/PyCharm.app; do
        if [ -x "$jdk/Contents/jbr/Contents/Home/bin/javac" ]; then
            export JAVA_HOME="$jdk/Contents/jbr/Contents/Home"
            break
        fi
    done
fi
export PATH="$tools:${JAVA_HOME:+$JAVA_HOME/bin:}$PATH"
export GOCACHE="$PWD/build/go-cache" GOMODCACHE="$PWD/build/mod"
export ZIG_GLOBAL_CACHE_DIR="$PWD/build/zig-cache"

fetch() {
    if [ ! -f "$1" ]; then
        curl --retry 3 -fsSL "$2" -o "$1.part"
        echo "$3  $1.part" | shasum -a 256 -c -
        mv "$1.part" "$1"
    else
        echo "$3  $1" | shasum -a 256 -c -
    fi
}

dependencies() {
    if [ ! -d "$src" ]; then
        fetch build/hev.tar.xz https://github.com/heiher/hev-socks5-tunnel/releases/download/2.21.0/hev-socks5-tunnel-2.21.0.tar.xz \
            c44024187f71ddcda046e719aae4176db53838601c0b76e92457046ef56c59fc
        tar -xf build/hev.tar.xz -C build
    fi
    if [ ! -x "$zig_dir/zig" ]; then
        fetch "build/zig-$host.tar.xz" "https://ziglang.org/download/0.14.1/zig-$host-0.14.1.tar.xz" "$zig_sha"
        tar -xf "build/zig-$host.tar.xz" -C build
    fi
    fetch build/r8.jar https://dl.google.com/dl/android/maven2/com/android/tools/r8/8.13.17/r8-8.13.17.jar \
        d31fd0dc751d48740009cdd9a485126acb1d0d14c59b9f05579479940f4adf74
    if [ ! -f "$jar" ]; then
        fetch build/platform.zip https://dl.google.com/android/repository/android-19_r04.zip \
            5efc3a3a682c1d49128daddb6716c433edf16e63349f32959b6207524ac04039
        unzip -qo build/platform.zip android-4.4.2/android.jar -d build
    fi
    android_tools
}

android_tools() {
    if [ ! -x "$tools/aapt" ]; then
        fetch "build/tools-$sdk.zip" "https://dl.google.com/android/repository/build-tools_r34-$sdk.zip" "$tools_sha"
        unzip -qo "build/tools-$sdk.zip" -d build
    fi
}

build_native() {
    (
        cd native
        go test ./...
        export GOOS=linux GOARCH=arm GOARM=7 CGO_ENABLED=0
        go vet ./...
        go build -trimpath -ldflags="-s -w" -o "$stage/bin/proxy" .
    )
    cc="$zig cc -target arm-linux-musleabi -mcpu=cortex_a9 -Os"
    make_cmd=make
    if command -v gmake >/dev/null; then make_cmd=gmake; fi
    "$make_cmd" -C "$src" -j4 static CC="$cc" PP="$cc -E" AR="$zig ar" CFLAGS="-Wno-error -Os"
    "$zig" cc -target arm-linux-musleabi -mcpu=cortex_a9 -static -Os -s \
        -I"$src/src" -x c native/tunnel.c.in -x none "$src/bin/libhev-socks5-tunnel.a" \
        "$src/third-part/yaml/bin/libyaml.a" "$src/third-part/lwip/bin/liblwip.a" \
        "$src/third-part/hev-task-system/bin/libhev-task-system.a" -o "$stage/bin/tunnel"
}

load_signing_key() {
    if [ -z "${APK_KEYSTORE_BASE64:-}" ] || [ -z "${APK_KEYSTORE_PASSWORD:-}" ]; then
        echo "Signed builds require APK_KEYSTORE_BASE64 and APK_KEYSTORE_PASSWORD." >&2
        exit 1
    fi
    # Isolate imported credentials from the persistent local signing key.
    signing_dir="$work"
    (
        umask 077
        printf '%s' "$APK_KEYSTORE_BASE64" | base64 -d > "$signing_dir/local.p12"
        printf '%s\n' "$APK_KEYSTORE_PASSWORD" > "$signing_dir/local.pass"
    )
    unset APK_KEYSTORE_BASE64 APK_KEYSTORE_PASSWORD
    if ! keytool -list -keystore "$signing_dir/local.p12" -storepass:file "$signing_dir/local.pass" >/dev/null; then
        echo "Cannot open the APK keystore. Check the keystore and password secrets." >&2
        exit 1
    fi
}

build_app() {
    javac -g:none --release 8 -Xlint:-options -encoding UTF-8 -cp "$jar" -d "$work/classes" app/MainActivity.java
    java -cp build/r8.jar com.android.tools.r8.D8 --release --min-api 19 --lib "$jar" \
        --output "$work" "$work"/classes/org/nemesis/socksproxy/*.class
    aapt package -f -M app/AndroidManifest.xml -I "$jar" -F "$work/unsigned.apk"
    (cd "$work" && zip -q unsigned.apk classes.dex)
    zipalign -f 4 "$work/unsigned.apk" "$work/aligned.apk"
    if [ "$signing_dir" = build ] && [ ! -e build/local.p12 ]; then
        (
            umask 077
            openssl rand -hex 24 >build/local.pass
            keytool -genkeypair -alias proxy -keyalg RSA -keysize 2048 -validity 10000 \
                -keystore build/local.p12 -storepass:file build/local.pass -dname 'CN=SOCKS5 Proxy'
        )
    fi
    apksigner sign --ks "$signing_dir/local.p12" --ks-pass "file:$signing_dir/local.pass" --min-sdk-version 19 \
        --v1-signing-enabled true --v4-signing-enabled false --out "$stage/app/Proxy.apk" "$work/aligned.apk"
}

notice() {
    printf '\n--- %s ---\n\n' "$1"
    cat "$2"
}

notices() {
    notice 'hev-socks5-tunnel 2.21.0' "$src/LICENSE"
    notice 'hev-socks5-core' "$src/src/core/LICENSE"
    for lib in hev-task-system lwip yaml; do
        notice "$lib" "$src/third-part/$lib/LICENSE"
    done
    notice 'Zig' "$zig_dir/LICENSE"
    notice 'musl' "$zig_dir/lib/libc/musl/COPYRIGHT"
    license="$(go env GOROOT)/LICENSE"
    test -f "$license" || license=/opt/local/share/doc/go/LICENSE
    notice 'Go' "$license"
    notice 'golang.org/x/sys' build/mod/golang.org/x/sys@v0.31.0/LICENSE
    notice 'vishvananda/netlink' build/mod/github.com/vishvananda/netlink@v1.3.1/LICENSE
    notice 'vishvananda/netns' build/mod/github.com/vishvananda/netns@v0.0.5/LICENSE
}

build_package() {
    dependencies
    stage="$work/package"
    mkdir -p "$work/classes" "$stage/bin" "$stage/app" "$stage/svc"
    cp package/NEMESIS.data "$stage/"
    cp package/svc/*.sh "$stage/svc/"
    build_native
    build_app
    notices >"$stage/NOTICE.txt"
    mkdir -p "$out"
    # NEMESIS expects the package descriptor at the ZIP root.
    (cd "$stage" && zip -q -X -MM "$work/network.socks5.zip" \
        NEMESIS.data NOTICE.txt app/Proxy.apk bin/proxy bin/tunnel svc/*.sh)
    mv "$work/network.socks5.zip" "$out/network.socks5.zip"
    cat >"$out/NEMESIS.data" <<'INSTALL'
[nemesis]
version=1.0
type=install
path=network.socks5.zip
INSTALL
}

verify() {
    python3 tests/package_check.py "$out"
    if [ -n "${NEMESIS_SOURCE:-}" ]; then
        native="$NEMESIS_SOURCE/native"
        cc -I"$native" tests/package_check.c "$native/zip.c" "$native/ini.c" "$native/meta.c" -lz -o "$work/package-check"
        "$work/package-check" "$out/network.socks5.zip" "$out/NEMESIS.data"
    fi
    shasum -a 256 "$out/network.socks5.zip" "$out/NEMESIS.data"
}

mkdir -p build
work=$(mktemp -d "$PWD/build/work.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
case "${1:-build}" in
    build) signing_dir=build; build_package ;;
    signed) load_signing_key; build_package ;;
    verify) android_tools ;;
    *) echo "Usage: $0 [build|signed|verify]" >&2; exit 2 ;;
esac
verify
