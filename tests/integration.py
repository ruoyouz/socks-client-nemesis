"""Test TCP and UDP forwarding in an isolated Linux network namespace.

Run as root in a fresh network namespace and a temporary working directory
containing build/proxy and bin/tunnel. The test changes network routes.
"""
import os
import socket
import subprocess
import threading
import time
from pathlib import Path

def ip(*args):
    return subprocess.check_output(["ip", *args], text=True)

assert os.getuid() == 0 and len(socket.if_nameindex()) == 1
assert not Path("settings").exists()
ip("link", "set", "lo", "up")
host = "172.20.10.1"
ip("addr", "add", host + "/32", "dev", "lo")
mock = socket.socket()
mock.bind((host, 9876))
mock.listen()
seen = []

def read(conn, n):
    b = conn.recv(n, socket.MSG_WAITALL)
    assert len(b)==n
    return b

def session(conn):
    with conn:
        conn.settimeout(5)
        assert read(conn, 3) == b"\x05\x01\x00"
        conn.sendall(b"\x05\x00")
        cmd = conn.recv(4, socket.MSG_WAITALL)
        if not cmd: return  # health check
        dst = read(conn, 6 if cmd[3] == 1 else 18)
        ok = b"\x05\0\0\1" + socket.inet_aton(host)
        if cmd[1] == 1:
            seen.append(dst)
            conn.sendall(ok + b"\0\0")
            conn.sendall(read(conn, 4).upper())
        else:
            assert cmd[1] == 3
            with socket.socket(type=socket.SOCK_DGRAM) as udp:
                udp.bind((host, 0))
                udp.settimeout(5)
                conn.sendall(ok + udp.getsockname()[1].to_bytes(2,"big"))
                packet, peer = udp.recvfrom(2000)
                assert packet[:4] == bytes([0,0,0,1])
                seen.append(packet[4:10])
                udp.sendto(packet[:10] + packet[10:].upper(),peer)
                conn.recv(1)

def listen():
    while True:
        conn, _ = mock.accept()
        threading.Thread(target=session,args=(conn,),daemon=True).start()

def rpc(line="GET"):
    with socket.socket(socket.AF_UNIX) as sock:
        sock.settimeout(3)
        sock.connect("\0org.nemesis.socksproxy.control")
        sock.sendall(line.encode()+b"\n")
        return sock.recv(1024).decode().strip()

def wait_for(phrase):
    for i in range(50):
        time.sleep(.1)
        try:
            status=rpc()
        except ConnectionRefusedError:
            continue
        if phrase in status:
            print(status,flush=True)
            return
    raise AssertionError(rpc())

def clean():
    for family in ["-4","-6"]:
        assert "lookup 198" not in ip(family,"rule")
    assert "nmsocks0" not in ip("link")

def terminate(proc):
    proc.terminate()
    assert proc.wait(timeout=3)==0
    clean()

threading.Thread(target=listen,daemon=True).start()
p=subprocess.Popen(["./build/proxy"])
try:
    wait_for("OFF 172.20.10.1:9876 Off")
    assert rpc("ON 127.0.0.1:1234").startswith("ERR")
    rpc("ON 172.20.10.1:9875")
    wait_for("Proxy unavailable")
    clean()
    rpc("ON 172.20.10.1:9876")
    wait_for("Connected")
    print(ip("rule"),flush=True)
    for af,addr in [(socket.AF_INET,"192.0.2.50"),(socket.AF_INET6,"2001:db8::53")]:
        with socket.socket(af) as tcp:
            tcp.settimeout(4)
            tcp.connect((addr,443))
            tcp.sendall(b"test")
            assert tcp.recv(4)==b"TEST"
            assert seen[-1]==socket.inet_pton(af,addr)+b"\x01\xbb"
    with socket.socket(type=socket.SOCK_DGRAM) as udp:
        udp.settimeout(4)
        udp.sendto(b"dns", ("192.0.2.51",53))
        assert udp.recvfrom(128)==(b"DNS",("192.0.2.51",53))
        assert seen[-1]==socket.inet_aton("192.0.2.51")+b"\0\x35"
    print("TCP4, TCP6, UDP port 53 passed",flush=True)
    assert "nmsocks0" in ip("route", "get", "10.1.2.3")
    assert "nmsocks0" not in ip("route", "get", "127.0.0.1")
    marked=subprocess.run(["ip","route","get","192.0.2.50","mark","0x20000000"],capture_output=True)
    assert marked.returncode != 0  # original namespace has no default route
    child = int(subprocess.check_output(["pgrep","-P",str(p.pid)]))
    os.kill(child,9)
    wait_for("Tunnel exited")
    clean()
    rpc("ON 172.20.10.1:9876")
    wait_for("Connected")
    terminate(p)
    p=subprocess.Popen(["./build/proxy"])
    wait_for("Connected")
    assert rpc("STOP")=="OFF 172.20.10.1:9876 Off"
    clean()
    ip("rule","add","priority","109","lookup","123")
    rpc("ON 172.20.10.1:9876")
    wait_for("Tunnel failed")
    clean()
    assert "lookup 123" in ip("rule")
    print("Restart, persistence, crash cleanup, conflict handling passed")
finally:
    if p.poll() is None: terminate(p)
