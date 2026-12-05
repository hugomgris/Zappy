#!/usr/bin/env python3
"""Minimal WSS observer used to exercise the server's observer paths."""
import base64, json, os, socket, ssl, struct, sys, time

HOST = os.environ.get("ZAPPY_TEST_HOST", "127.0.0.1")
PORT = int(os.environ.get("ZAPPY_TEST_PORT", "18674"))


def connect():
    ctx = ssl.create_default_context()
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE
    raw = socket.create_connection((HOST, PORT), timeout=5)
    s = ctx.wrap_socket(raw, server_hostname=HOST)
    key = base64.b64encode(os.urandom(16)).decode()
    s.sendall((f"GET / HTTP/1.1\r\nHost: {HOST}:{PORT}\r\nUpgrade: websocket\r\n"
               f"Connection: Upgrade\r\nSec-WebSocket-Key: {key}\r\n"
               f"Sec-WebSocket-Version: 13\r\n\r\n").encode())
    resp = b""
    while b"\r\n\r\n" not in resp:
        resp += s.recv(1)
    assert b"101" in resp.split(b"\r\n")[0], resp
    return s


def send(s, obj):
    data = json.dumps(obj).encode()
    mask = os.urandom(4)
    hdr = bytes([0x81])
    n = len(data)
    if n < 126:
        hdr += bytes([0x80 | n])
    else:
        hdr += bytes([0x80 | 126]) + struct.pack(">H", n)
    s.sendall(hdr + mask + bytes(b ^ mask[i % 4] for i, b in enumerate(data)))


def recv_exact(s, n):
    buf = b""
    while len(buf) < n:
        chunk = s.recv(n - len(buf))
        if not chunk:
            raise EOFError
        buf += chunk
    return buf


def recv(s):
    h = recv_exact(s, 2)
    n = h[1] & 0x7F
    if n == 126:
        n = struct.unpack(">H", recv_exact(s, 2))[0]
    elif n == 127:
        n = struct.unpack(">Q", recv_exact(s, 8))[0]
    return json.loads(recv_exact(s, n))


def login():
    s = connect()
    first = recv(s)
    send(s, {"type": "login", "key": "SOME_KEY", "role": "observer"})
    msgs = [first]
    s.settimeout(3)
    try:
        for _ in range(3):
            msgs.append(recv(s))
    except Exception:
        pass
    return s, msgs


def snapshot_tick(msgs):
    for m in msgs:
        if isinstance(m, dict) and "game" in m:
            return m["game"].get("tick"), m["game"].get("time_unit")
    return None, None


if __name__ == "__main__":
    s, msgs = login()
    print("login replies:", [m.get("type") for m in msgs if isinstance(m, dict)])
    t1, tu1 = snapshot_tick(msgs)
    print("snapshot #1 t(divider)=%s game_clock=%s" % (t1, tu1))
    assert t1 is not None and tu1 is not None, "Missing initial snapshot"

    send(s, {"type": "observer", "action": "time"})
    for bad in ("abc", "-5", "0", "12x", ""):
        send(s, {"type": "observer", "action": "time", "arg": bad})
    time.sleep(0.5)
    send(s, {"type": "observer", "action": "time", "arg": "5"})
    time.sleep(1.0)
    s.close()

    time.sleep(1.0)
    s2, msgs2 = login()
    t2, tu2 = snapshot_tick(msgs2)
    print("snapshot #2 t(divider)=%s game_clock=%s" % (t2, tu2))
    assert t2 == 5, f"Expected divider 5, got {t2}"
    assert tu2 >= tu1, f"Clock jumped backwards: {tu1} -> {tu2}"
    s2.close()
    print("server still accepts observers after abrupt disconnects: OK")
