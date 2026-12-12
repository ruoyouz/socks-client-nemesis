package main

import (
	"io"
	"net"
	"strings"
	"testing"
)

func TestParseConfig(t *testing.T) {
	for _, s := range []string{"OFF " + defaultServer, "ON 10.0.1.3:65535", "ON 192.0.2.1:1"} {
		c, err := parseConfig(s)
		if err != nil || c.String() != s {
			t.Fatalf("%s: %v", s, err)
		}
		if len(c.yaml()) >= 1024 || !strings.Contains(c.yaml(), "mark: 536870912") {
			t.Fatal("bad engine configuration")
		}
	}
	for _, s := range []string{"ON 127.0.0.1:123", "ON 0.0.0.0:3", "ON 224.1.1.1:3", "ON dns.example:80",
		"ON 10.0.0.1:0", "OFF 10.0.0.1:65536", "ON [::1]:80", "ON 1.2.3.4:56\nmore",
		"ON 198.18.0.1:7000", "GET 8.8.8.8:1", "ON 1.1.1.1:123; echo invalid"} {
		if _, err := parseConfig(s); err == nil {
			t.Errorf("accepted %s", s)
		}
	}
}

func TestGreeting(t *testing.T) {
	for _, response := range []string{"\x05\x00", "\x05\xff", "\x05\x02", "\x04\x00", "\x05"} {
		server, client := net.Pipe()
		go func() {
			defer server.Close()
			b := make([]byte, 3)
			if _, err := io.ReadFull(server, b); err == nil && string(b) == "\x05\x01\x00" {
				server.Write([]byte(response))
			}
		}()
		err := negotiate(client)
		client.Close()
		if (err == nil) != (response == "\x05\x00") {
			t.Errorf("%q: %v", response, err)
		}
	}
}
