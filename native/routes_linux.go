package main

import (
	"context"
	"errors"
	"fmt"
	"log"
	"net"
	"os"
	"os/exec"
	"strings"
	"syscall"
	"time"

	nl "github.com/vishvananda/netlink"
	"golang.org/x/sys/unix"
)

const (
	device   = "nmsocks0"
	table    = 198
	priority = 109
)

func probe(ctx context.Context, c config) error {
	d := net.Dialer{Timeout: 3 * time.Second, Control: func(_, _ string, raw syscall.RawConn) error {
		var markErr error
		err := raw.Control(func(fd uintptr) { markErr = unix.SetsockoptInt(int(fd), unix.SOL_SOCKET, unix.SO_MARK, mark) })
		if err != nil {
			return err
		}
		return markErr
	}}
	conn, err := d.DialContext(ctx, "tcp4", c.server.String())
	if err != nil {
		return err
	}
	defer conn.Close()
	return negotiate(conn)
}

// iif lo matches locally originated traffic. HEV and the health probe set
// SO_MARK on their sockets so even an off-subnet UDP relay avoids recursion.
func policy(family int) *nl.Rule {
	r := nl.NewRule()
	mask := uint32(mark)
	r.Family, r.Priority, r.Table, r.IifName, r.Mask = family, priority, table, "lo", &mask
	return r
}

func owned(r nl.Rule) bool {
	return r.Priority == priority && r.Table == table && r.IifName == "lo" &&
		r.Mask != nil && *r.Mask == mark && r.Mark == 0 && !r.Invert &&
		r.Src == nil && r.Dst == nil && r.OifName == ""
}

func families() []int {
	result := []int{nl.FAMILY_V4}
	if _, err := os.Stat("/proc/net/if_inet6"); err == nil {
		result = append(result, nl.FAMILY_V6)
	}
	return result
}

// No table flushes. Device routes disappear when the last TUN fd closes.
// A forced service kill can leave a selector pointing at an empty table.
func cleanup() {
	for _, family := range families() {
		rules, err := nl.RuleList(family)
		if err != nil {
			log.Print("list rules: ", err)
			continue
		}
		for _, r := range rules {
			if owned(r) {
				if err := nl.RuleDel(policy(family)); err != nil {
					log.Print("remove rule: ", err)
				}
			}
		}
	}
}

func checkFree(family int) error {
	rules, err := nl.RuleList(family)
	if err != nil {
		return err
	}
	for _, r := range rules {
		if r.Priority == priority || r.Table == table {
			return errors.New("routing priority or table already in use")
		}
	}
	routes, err := nl.RouteListFiltered(family, &nl.Route{Table: table}, nl.RT_FILTER_TABLE)
	if err != nil {
		return err
	}
	if len(routes) > 0 {
		return errors.New("routing table occupied")
	}
	return nil
}

func openTun() (*os.File, error) {
	f, err := os.OpenFile("/dev/tun", os.O_RDWR, 0)
	if os.IsNotExist(err) {
		f, err = os.OpenFile("/dev/net/tun", os.O_RDWR, 0)
	}
	if err != nil {
		return nil, err
	}
	req, err := unix.NewIfreq(device)
	if err == nil {
		req.SetUint16(unix.IFF_TUN | unix.IFF_NO_PI | unix.IFF_TUN_EXCL)
		err = unix.IoctlIfreq(int(f.Fd()), unix.TUNSETIFF, req)
	}
	if err != nil {
		f.Close()
		return nil, err
	}
	return f, nil
}

// Route unicast, including private subnets and DNS. Leave link-local,
// multicast and reserved destinations to the platform. Local table wins first.
var prefixes = map[int][]string{
	nl.FAMILY_V4: {"0.0.0.0/1", "128.0.0.0/3", "160.0.0.0/5", "168.0.0.0/8",
		"169.0.0.0/9", "169.128.0.0/10", "169.192.0.0/11", "169.224.0.0/12",
		"169.240.0.0/13", "169.248.0.0/14", "169.252.0.0/15", "169.255.0.0/16",
		"170.0.0.0/7", "172.0.0.0/6", "176.0.0.0/4", "192.0.0.0/3"},
	nl.FAMILY_V6: {"::/1", "8000::/2", "c000::/3", "e000::/4", "f000::/5", "f800::/6", "fc00::/7", "fe00::/9"},
}

func prepare() error {
	link, err := nl.LinkByName(device)
	if err != nil {
		return err
	}
	if err = nl.LinkSetMTU(link, 1400); err != nil {
		return err
	}
	for _, family := range families() {
		if err = checkFree(family); err != nil {
			return err
		}
		addr := "198.18.0.1/32"
		if family == nl.FAMILY_V6 {
			addr = "fd91:54:198::1/128"
		}
		a, err := nl.ParseAddr(addr)
		if err != nil {
			return err
		}
		if family == nl.FAMILY_V6 {
			a.Flags = unix.IFA_F_NODAD
		}
		if err = nl.AddrAdd(link, a); err != nil {
			return err
		}
	}
	if err = nl.LinkSetUp(link); err != nil {
		return err
	}
	for _, family := range families() {
		for _, cidr := range prefixes[family] {
			_, dst, err := net.ParseCIDR(cidr)
			if err != nil {
				return err
			}
			r := &nl.Route{LinkIndex: link.Attrs().Index, Table: table, Dst: dst, Scope: nl.SCOPE_LINK}
			if err = nl.RouteAdd(r); err != nil {
				return fmt.Errorf("route %s: %w", cidr, err)
			}
		}
	}
	return nil
}

type tunnel struct {
	cmd   *exec.Cmd
	done  chan error
	rules []*nl.Rule
}

func (t *tunnel) stop() {
	for _, r := range t.rules {
		if err := nl.RuleDel(r); err != nil {
			log.Print("remove rule: ", err)
		}
	}
	_ = t.cmd.Process.Kill()
	<-t.done
}

func start(c config) (*tunnel, error) {
	f, err := openTun()
	if err != nil {
		return nil, fmt.Errorf("open TUN: %w", err)
	}
	defer f.Close()
	if err = prepare(); err != nil {
		return nil, fmt.Errorf("configure TUN: %w", err)
	}
	cmd := exec.Command("./bin/tunnel")
	cmd.SysProcAttr = &syscall.SysProcAttr{Pdeathsig: syscall.SIGKILL}
	cmd.ExtraFiles = []*os.File{f}
	cmd.Stdin = strings.NewReader(c.yaml())
	cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
	if err = cmd.Start(); err != nil {
		return nil, err
	}
	t := &tunnel{cmd: cmd, done: make(chan error, 1)}
	go func() { t.done <- cmd.Wait(); close(t.done) }()
	select {
	case err := <-t.done:
		return nil, fmt.Errorf("tunnel failed during startup: %v", err)
	case <-time.After(150 * time.Millisecond):
	}
	for _, family := range families() {
		r := policy(family)
		if err = nl.RuleAdd(r); err != nil {
			t.stop()
			return nil, fmt.Errorf("add rule: %w", err)
		}
		t.rules = append(t.rules, r)
	}
	return t, nil
}
