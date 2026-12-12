#!/system/bin/sh
cd /data/nemesis/apps/network.socks5 || exit 1
exec ./bin/proxy cleanup
