package main

import (
	"errors"
	"fmt"
	"io"
	"net"
	"net/netip"
	"os"
	"strings"
	"time"
)

const mark = 0x20000000
const defaultServer = "172.20.10.1:9876"

type config struct {
	enabled bool
	server  netip.AddrPort
}

func parseConfig(s string) (config, error) {
	action, endpoint, _ := strings.Cut(s, " ")
	addr, err := netip.ParseAddrPort(endpoint)
	if (action != "ON" && action != "OFF") || err != nil || !addr.Addr().Is4() ||
		addr.Port() == 0 || !addr.Addr().IsGlobalUnicast() || addr.Addr().String() == "198.18.0.1" {
		return config{}, errors.New("Enter a unicast IPv4 address and port 1-65535")
	}
	return config{action == "ON", addr}, nil
}

func (c config) String() string {
	action := "OFF"
	if c.enabled {
		action = "ON"
	}
	return action + " " + c.server.String()
}

func (c config) save() error {
	if err := os.WriteFile("settings.tmp", []byte(c.String()), 0600); err != nil {
		return err
	}
	return os.Rename("settings.tmp", "settings")
}

func (c config) yaml() string {
	return fmt.Sprintf(`tunnel:
  mtu: 1400
socks5:
  address: '%s'
  port: %d
  udp: 'udp'
  mark: %d
misc:
  max-session-count: 256
  log-file: stderr
  log-level: error
`, c.server.Addr(), c.server.Port(), mark)
}

// Negotiate without asking the proxy to contact a third party.
func negotiate(conn net.Conn) error {
	if err := conn.SetDeadline(time.Now().Add(2 * time.Second)); err != nil {
		return err
	}
	if _, err := conn.Write([]byte{5, 1, 0}); err != nil {
		return err
	}
	var reply [2]byte
	if _, err := io.ReadFull(conn, reply[:]); err != nil {
		return err
	}
	if reply != [2]byte{5, 0} {
		return errors.New("server refused SOCKS5 without authentication")
	}
	return nil
}
