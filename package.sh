#!/bin/sh
set -eu
cd "$(dirname "$0")"
nemesis=${NEMESIS_SOURCE:-"../hmg_nemesis/NEMESIS Source"}
src=build/hev-socks5-tunnel-2.21.0
zig=build/zig-x86_64-macos-0.14.1
notice() {
    printf '\n--- %s ---\n\n' "$1"
    cat "$2"
}
{
    notice 'hev-socks5-tunnel 2.21.0' "$src/LICENSE"
    notice 'hev-socks5-core' "$src/src/core/LICENSE"
    for lib in hev-task-system lwip yaml; do
        notice "$lib" "$src/third-part/$lib/LICENSE"
    done
    notice 'Zig' "$zig/LICENSE"
    notice 'musl' "$zig/lib/libc/musl/COPYRIGHT"
    license="$(go env GOROOT)/LICENSE"
    test -f "$license" || license=/opt/local/share/doc/go/LICENSE
    notice 'Go' "$license"
    notice 'golang.org/x/sys' build/mod/golang.org/x/sys@v0.31.0/LICENSE
    notice 'vishvananda/netlink' build/mod/github.com/vishvananda/netlink@v1.3.1/LICENSE
    notice 'vishvananda/netns' build/mod/github.com/vishvananda/netns@v0.0.5/LICENSE
} > package/NOTICE.txt
mkdir -p usb/packages
for path in bin/proxy bin/tunnel app/Proxy.apk svc/install.sh svc/start.sh svc/remove.sh; do
    test -s "package/$path"
done
python3 "$nemesis/tools/make_nemesis_package.py" package -o usb/packages/network.socks5.zip
unzip -tq usb/packages/network.socks5.zip
(cd usb && zip -q -X -0 ../network.socks5-usb.zip NEMESIS.data packages/network.socks5.zip)
unzip -tq network.socks5-usb.zip
