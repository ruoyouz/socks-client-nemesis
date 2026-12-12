# SOCKS5 Client for NEMESIS

Do you want to connect your head-unit to your phone's hotspot but your carrier blocks tethering or limits the speed/has a data cap? Look no further because this SOCKS5 client package for NEMESIS routes your vehicle's internet traffic through a SOCKS5 proxy running on your phone, so your carrier will only see regular traffic from your phone, bypassing those restrictions seamlessly.

## Install from USB

1. Extract **network.socks5-usb.zip** to the root of a FAT32 or exFAT USB drive. Alternatively, copy the contents of the **usb** directory. The drive should contain **NEMESIS.data** and **packages/network.socks5.zip**. Leave the inner ZIP intact.
2. With the vehicle parked and Android running, insert the drive and confirm installation in NEMESIS.
3. Connect the head unit to the network serving the proxy. Open **My Packages → SOCKS5 Proxy → Launch**.
4. Tap **Connect** for **172.20.10.1:9876**. For another server, tap the address or port and type on the keypad. Typing replaces the selected field. DEL removes one character. **Use default** restores the default fields. **Connect** saves and applies them.
5. Check **Connected**, then test a new request and confirm it appears at your proxy. The status confirms a SOCKS5 greeting and tunnel startup. It cannot verify the server's external connectivity or UDP support.

The initial state is off. The saved server and enabled state survive reboot. **Turn off** stops routing and clears automatic connection on boot. Reinstalling or updating via NEMESIS removes the previous package directory and resets settings.

## Network behavior

- Use a trusted, reachable IPv4 SOCKS5 **server** accepting connections without authentication. SOCKS5 adds no encryption. The proxy can observe destinations and unencrypted content. 
  - for iPhone users, may I suggest [this repo](https://github.com/nneonneo/ios-socks-server) paired with either Pythonista or a free Python IDE? Surge 6 (paid) and some other apps should also work but I haven't tried.
  - plenty of options for Android. Just make sure it's a **server** and not a client.
- Loopback, the unit's own addresses, link-local traffic, broadcast, multicast and the proxy transport stay outside the tunnel. SOCKS5 cannot relay arbitrary IP protocols such as ICMP. Existing connections, interface-bound apps and higher-priority platform routes may behave differently. Private network routing can affect wireless projection or local services.
- This is fail-open. Traffic can go direct at startup, between connections and after failure. The service checks the SOCKS5 greeting before setup and roughly every 15 seconds thereafter. On a failed check or tunnel exit it restores ordinary routing and retries after 10 seconds. There is no kill switch.
- The root service requires TUN, dual-stack sockets, SO_MARK and policy routing. It uses a temporary nmsocks0 interface, IP addresses 198.18.0.1 and fd91:54:198::1, table 198, priority 109 and mark bit 0x20000000. It refuses to overwrite an occupied table or priority. No stock files, default routes, Android proxy settings or firewall chains are replaced.

## Troubleshooting and removal

If the app reports **Proxy unavailable**, check network reachability, address, port and authentication. For **Tunnel failed** or **Service unavailable**, open NEMESIS Manager's service logs for **network.socks5/proxy**. Firmware kernel support and SELinux policy can affect operation. The package does not change SELinux.

For immediate recovery, tap **Turn off** or stop the service in NEMESIS. Use **My Packages → SOCKS5 Proxy → Uninstall** to remove the APK, daemon and stored configuration. The CLI equivalents are below.

```sh
nemesis service status network.socks5/proxy
nemesis log service network.socks5/proxy
nemesis service stop network.socks5/proxy
nemesis uninstall network.socks5
```

## Build and verify

The supplied ZIPs are ready to install. To rebuild on Intel macOS, put the NEMESIS source checkout beside this folder or set NEMESIS_SOURCE to its NEMESIS Source directory. Use Go 1.23 or later, a JDK with Java 8 release support, GNU make as gmake, Xcode command-line tools, Python 3, OpenSSL, curl, tar, zip and unzip. Put the JDK bin directory on PATH. Run from this folder.

```sh
./fetch.sh
./build-engine.sh
./build-controller.sh
./build-app.sh
./package.sh
./verify.sh
```

The fetch script verifies pinned downloads. The APK uses a locally generated signing key kept in build/local.p12 with build/local.pass. Keep both private and retain them for later builds. Only the package directory goes into the NEMESIS ZIP.
