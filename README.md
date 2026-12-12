# SOCKS5 Client for NEMESIS

Route TCP and UDP traffic from a Hyundai Gen5W head unit through a SOCKS5 server on your phone or another reachable device. The default server is `172.20.10.1:9876`.

**The head unit can connect directly when the proxy is unavailable.** The service retries automatically, but it does not block traffic while reconnecting.

## Requirements

- An Android Gen5W head unit with NEMESIS installed. The kernel must support TUN, dual-stack sockets, `SO_MARK` and policy routing.
- A trusted SOCKS5 server with an IPv4 address and no authentication. DNS and other UDP traffic require `UDP ASSOCIATE` support. SOCKS5 adds no encryption.
- If you use a phone hotspot, choose an app that accepts SOCKS5 connections from other devices. On iOS, see [ios-socks-server](https://github.com/nneonneo/ios-socks-server) and [Surge 6](https://apps.apple.com/us/app/surge-6/id1442620678).

## Install and connect

1. Download `NEMESIS.data` and `network.socks5.zip` from the [rolling prerelease](https://github.com/ruoyouz/socks-client-nemesis/releases/tag/rolling). Copy both files to the root of a FAT32 or exFAT USB drive. Leave the ZIP intact.
2. With the vehicle parked and Android running, insert the drive and confirm installation in NEMESIS.
3. Start the SOCKS5 server and connect the head unit to its network.
4. Open **My Packages → SOCKS5 Proxy → Launch**. Tap the address or port to edit it with the keypad. **Use default** restores `172.20.10.1:9876`.
5. Tap **Connect** to save the settings and start routing. Once **Connected** appears, make a new request from the head unit and check the server log.

The proxy starts off on first install. The address, port and connection preference survive reboots. **Turn off** stops the tunnel and disables automatic reconnection. Updating or reinstalling the package resets the settings.

## Routing and troubleshooting

The tunnel includes private networks, which can affect wireless projection and other local services. Loopback, the head unit's own addresses, link-local traffic, broadcast, multicast and the proxy connection stay outside the tunnel. Existing connections and apps bound to a specific interface may bypass it. SOCKS5 cannot relay ICMP.

The service checks the proxy about every 15 seconds. If a check fails or the tunnel exits, it restores direct routing and retries after 10 seconds.

| Symptom | What to check |
| --- | --- |
| **Proxy unavailable** | Check the server address, port, hotspot access and authentication settings. |
| **Connected**, but sites fail to load | The SOCKS5 handshake succeeded and the tunnel started. Check the server's internet access and UDP relay for DNS. |
| **Tunnel failed** or **Service unavailable** | Open the `network.socks5/proxy` log in NEMESIS Manager. Check kernel support, SELinux permissions and routing conflicts. The service needs routing table 198 and rule priority 109. |

From a head-unit shell, use `nemesis service status network.socks5/proxy` to check the service and `nemesis log service network.socks5/proxy` to read its log.

To remove the app, service and settings, choose **My Packages → SOCKS5 Proxy → Uninstall**.

## Build from source

Supported hosts are x86-64 Linux and Intel macOS. Install Go 1.23+, a JDK with Java 8 release support, GNU Make, Python 3, OpenSSL, curl, shasum, tar with xz support, zip and unzip. On macOS, install GNU Make as `gmake`.

```sh
./build.sh
```

The first build downloads the toolchain and dependencies. The script tests the controller, builds the ARMv7 binaries, signs the APK and verifies the package. Both installation files appear in `out/`. Run `./build.sh verify` to check an existing build.

Local builds reuse the signing key in `build/local.p12` and its password in `build/local.pass`. Keep both private and back them up before clearing `build/`.
