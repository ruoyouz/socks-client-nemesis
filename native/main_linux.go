package main

import (
	"bufio"
	"context"
	"fmt"
	"io"
	"log"
	"net"
	"os"
	"os/signal"
	"runtime"
	"strings"
	"syscall"
	"time"

	"golang.org/x/sys/unix"
)

const socketName = "@org.nemesis.socksproxy.control"

type request struct {
	line  string
	reply chan string
}

func allowed(conn *net.UnixConn) bool {
	raw, err := conn.SyscallConn()
	if err != nil {
		return false
	}
	var cred *unix.Ucred
	err = raw.Control(func(fd uintptr) {
		cred, _ = unix.GetsockoptUcred(int(fd), unix.SOL_SOCKET, unix.SO_PEERCRED)
	})
	if err != nil || cred == nil {
		return false
	}
	if cred.Uid == 0 {
		return true
	}
	var st unix.Stat_t
	return unix.Stat("/data/data/org.nemesis.socksproxy", &st) == nil && st.Uid == cred.Uid && st.Uid >= 10000
}

func handle(c *net.UnixConn, ch chan<- request) {
	defer c.Close()
	if !allowed(c) {
		return
	}
	c.SetDeadline(time.Now().Add(2 * time.Second))
	line, err := bufio.NewReader(io.LimitReader(c, 64)).ReadString('\n')
	if err != nil {
		return
	}
	req := request{strings.TrimSuffix(line, "\n"), make(chan string, 1)}
	ch <- req
	fmt.Fprintln(c, <-req.reply)
}

func serve(l *net.UnixListener, ch chan<- request) {
	defer close(ch)
	for {
		conn, err := l.AcceptUnix()
		if err != nil {
			return
		}
		handle(conn, ch)
	}
}

func checkAsync(ctx context.Context, snapshot config) (<-chan error, context.CancelFunc) {
	pctx, cancel := context.WithCancel(ctx)
	result := make(chan error, 1)
	go func() { result <- probe(pctx, snapshot) }()
	return result, cancel
}

func monitor(ctx context.Context, requests <-chan request) {
	// Keep the parent thread of the tunnel alive for PR_SET_PDEATHSIG.
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()
	c, _ := parseConfig("OFF " + defaultServer)
	if data, err := os.ReadFile("settings"); err == nil {
		if saved, err := parseConfig(string(data)); err == nil {
			c = saved
		}
	}
	var active *tunnel
	var died <-chan error
	var retry <-chan time.Time
	var checked <-chan error
	var cancel context.CancelFunc
	status := "Off"
	stop := func() {
		if cancel != nil {
			cancel()
			cancel = nil
		}
		checked, retry, died = nil, nil, nil
		if active != nil {
			active.stop()
			active = nil
		}
	}
	defer stop()
	apply := func() {
		stop()
		status = "Off"
		if c.enabled {
			status = "Checking proxy"
			retry = time.After(0)
		}
	}
	fail := func(msg string, err error) {
		stop()
		if status != msg {
			log.Print(msg, ": ", err)
		}
		status = msg
		retry = time.After(10 * time.Second)
	}
	apply()
	for {
		select {
		case <-ctx.Done():
			return
		case req, ok := <-requests:
			if !ok {
				return
			}
			if req.line != "GET" {
				next, err := parseConfig(req.line)
				if req.line == "STOP" {
					next = c
					next.enabled = false
					err = nil
				}
				if err != nil {
					req.reply <- "ERR " + err.Error()
					continue
				}
				if err = next.save(); err != nil {
					req.reply <- "ERR Cannot save settings"
					continue
				}
				if next != c || active == nil {
					c = next
					apply()
				}
			}
			req.reply <- c.String() + " " + status
		case <-retry:
			retry = nil
			checked, cancel = checkAsync(ctx, c)
		case err := <-checked:
			checked = nil
			cancel()
			cancel = nil
			if err != nil {
				fail("Proxy unavailable. Direct, retrying", err)
				continue
			}
			if active == nil {
				cleanup()
				active, err = start(c)
				if err != nil {
					fail("Tunnel failed. Direct, see service log", err)
					continue
				}
				died = active.done
				status = "Connected"
				log.Print(status)
			}
			retry = time.After(15 * time.Second)
		case err := <-died:
			fail("Tunnel exited. Direct, retrying", err)
		}
	}
}

func main() {
	if len(os.Args) == 2 && os.Args[1] == "cleanup" {
		cleanup()
		return
	}
	l, err := net.ListenUnix("unix", &net.UnixAddr{Name: socketName, Net: "unix"})
	if err != nil {
		log.Fatal(err)
	}
	defer l.Close()
	ctx, cancel := signal.NotifyContext(context.Background(), syscall.SIGTERM, syscall.SIGINT)
	defer cancel()
	cleanup()
	requests := make(chan request)
	go serve(l, requests)
	monitor(ctx, requests)
}
