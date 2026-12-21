#!/usr/bin/env python3
"""S7a integration test: RFC 4242 GRAPHIC handshake, initial dump, queries, and ppo pushes."""
import base64
import json
import os
import socket
import ssl
import struct
import time

PLAIN_PORT = int(os.environ.get("ZAPPY_PLAIN_PORT", "18675"))
WSS_PORT = int(os.environ.get("ZAPPY_TEST_PORT", "18674"))


class LineConn:
    def __init__(self, port=PLAIN_PORT, timeout=3.0):
        self.sock = socket.create_connection(("127.0.0.1", port), timeout=timeout)
        self.sock.settimeout(timeout)
        self.buf = b""

    def recv_line(self, timeout=3.0):
        self.sock.settimeout(timeout)
        deadline = time.monotonic() + timeout
        while b"\n" not in self.buf:
            rem = deadline - time.monotonic()
            if rem <= 0:
                raise TimeoutError(f"Timed out waiting for line; buf={self.buf!r}")
            self.sock.settimeout(rem)
            chunk = self.sock.recv(4096)
            if not chunk:
                raise ConnectionError(f"EOF while waiting for line; buf={self.buf!r}")
            self.buf += chunk
        line, self.buf = self.buf.split(b"\n", 1)
        text = line.decode("ascii")
        assert not text.lstrip().startswith("{"), f"JSON leaked onto plain line stream: {text!r}"
        return text

    def recv_event(self, timeout=3.0):
        """Next line that is not an asynchronous tile update.

        With SPAWN_MORE_RESOURCES=y (the shipped default) the server pushes `bct X Y ...` to
        GRAPHIC clients whenever resources respawn (RFC 4242), at any moment, so a test that
        expects one specific reply or event must skip them. Tests about bct itself use
        recv_bct_tiles() / recv_bct_for()."""
        while True:
            line = self.recv_line(timeout)
            if not line.startswith("bct "):
                return line

    def recv_bct_tiles(self, count, width=10, height=10):
        """Read bct lines until `count` distinct tiles have been seen (a respawn push may repeat one)."""
        seen = {}
        for _ in range(count * 2):
            line = self.recv_line()
            parts = line.split()
            assert len(parts) == 10 and parts[0] == "bct", f"bad bct line: {line!r}"
            x, y = int(parts[1]), int(parts[2])
            assert 0 <= x < width and 0 <= y < height
            for q in parts[3:]:
                assert int(q) >= 0
            seen[(x, y)] = line
            if len(seen) == count:
                return seen
        raise AssertionError(f"expected {count} distinct tiles, got {len(seen)}")

    def recv_bct_for(self, x, y):
        """The `bct x y ...` line, skipping respawn pushes for other tiles."""
        while True:
            line = self.recv_line()
            if line.startswith(f"bct {x} {y} "):
                return line

    def send_line(self, text):
        self.sock.sendall((text + "\n").encode("ascii"))

    def drain_lines(self, wait_s=0.15):
        lines = []
        end = time.monotonic() + wait_s
        while time.monotonic() < end:
            if b"\n" in self.buf:
                line, self.buf = self.buf.split(b"\n", 1)
                text = line.decode("ascii")
                assert not text.lstrip().startswith("{"), f"JSON leaked onto plain line stream: {text!r}"
                lines.append(text)
                continue
            self.sock.settimeout(max(0.02, end - time.monotonic()))
            try:
                chunk = self.sock.recv(4096)
                if not chunk:
                    break
                self.buf += chunk
            except socket.timeout:
                break
        while b"\n" in self.buf:
            line, self.buf = self.buf.split(b"\n", 1)
            lines.append(line.decode("ascii"))
        return lines

    def close(self):
        try:
            self.sock.close()
        except Exception:
            pass


class MiniWss:
    def __init__(self, port=WSS_PORT):
        raw = socket.create_connection(("127.0.0.1", port), timeout=3.0)
        ctx = ssl.create_default_context()
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE
        self.s = ctx.wrap_socket(raw, server_hostname="127.0.0.1")
        self.s.settimeout(3.0)
        key = base64.b64encode(os.urandom(16)).decode()
        req = (
            f"GET / HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\n"
            f"Upgrade: websocket\r\nConnection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n"
        )
        self.s.sendall(req.encode())
        resp = b""
        while b"\r\n\r\n" not in resp:
            resp += self.s.recv(4096)
        assert b"101" in resp.split(b"\r\n", 1)[0], f"WS upgrade failed: {resp!r}"
        self.extra = resp.split(b"\r\n\r\n", 1)[1]

    def _read_exact(self, n):
        out = b""
        while len(out) < n:
            if self.extra:
                take = self.extra[: n - len(out)]
                self.extra = self.extra[len(take) :]
                out += take
            else:
                chunk = self.s.recv(n - len(out))
                if not chunk:
                    raise ConnectionError("WSS EOF")
                out += chunk
        return out

    def recv_json(self):
        b0, b1 = self._read_exact(2)
        ln = b1 & 0x7F
        if ln == 126:
            (ln,) = struct.unpack("!H", self._read_exact(2))
        elif ln == 127:
            (ln,) = struct.unpack("!Q", self._read_exact(8))
        if b1 & 0x80:
            mask = self._read_exact(4)
            payload = bytes(b ^ mask[i % 4] for i, b in enumerate(self._read_exact(ln)))
        else:
            payload = self._read_exact(ln)
        return json.loads(payload.decode())

    def send_json(self, obj):
        data = json.dumps(obj).encode()
        mask = os.urandom(4)
        hdr = bytearray([0x81])
        if len(data) < 126:
            hdr.append(0x80 | len(data))
        elif len(data) < 65536:
            hdr.append(0x80 | 126)
            hdr.extend(struct.pack("!H", len(data)))
        else:
            hdr.append(0x80 | 127)
            hdr.extend(struct.pack("!Q", len(data)))
        hdr.extend(mask)
        masked = bytes(b ^ mask[i % 4] for i, b in enumerate(data))
        self.s.sendall(bytes(hdr) + masked)

    def close(self):
        try:
            self.s.close()
        except Exception:
            pass


def ai_connect(team="team1"):
    c = LineConn()
    assert c.recv_line() == "BIENVENUE"
    c.send_line(team)
    slots = int(c.recv_line())
    assert slots >= 0
    dims = c.recv_line().split()
    assert dims == ["10", "10"], f"unexpected dims {dims}"
    return c


def move_torus(x, y, o, w=10, h=10):
    # RFC orientation: 1=N, 2=E, 3=S, 4=W
    if o == 1:
        return x, (y - 1) % h
    if o == 2:
        return (x + 1) % w, y
    if o == 3:
        return x, (y + 1) % h
    if o == 4:
        return (x - 1) % w, y
    raise ValueError(f"bad orientation {o}")


def main():
    # 1. Connect an AI player and lay an egg so initial GRAPHIC dump has both pnw and enw
    p1 = ai_connect("team1")
    p1.send_line("fork")
    assert p1.recv_line(timeout=3.0) == "ok"

    # Also connect a WSS JSON observer to verify coexistence
    wss_obs = MiniWss()
    bv = wss_obs.recv_json()
    assert bv.get("type") == "bienvenue"
    wss_obs.send_json({"type": "login", "key": "SOME_KEY", "role": "observer"})
    snap = wss_obs.recv_json()
    assert "map" in snap, f"expected map snapshot on WSS observer, got {snap}"
    ok_obs = wss_obs.recv_json()
    assert ok_obs.get("type") == "ok"

    # 2. Connect GRAPHIC client on plain-text -p port
    gfx = LineConn()
    assert gfx.recv_event() == "BIENVENUE"
    gfx.send_line("GRAPHIC")

    msz = gfx.recv_event()
    assert msz == "msz 10 10", f"expected 'msz 10 10', got {msz!r}"

    sgt = gfx.recv_event()
    assert sgt == "sgt 100", f"expected 'sgt 100', got {sgt!r}"

    bct_coords = set(gfx.recv_bct_tiles(100))
    assert len(bct_coords) == 100, f"expected 100 distinct tiles, got {len(bct_coords)}"

    tnas = [gfx.recv_event(), gfx.recv_event()]
    assert tnas == ["tna team1", "tna team2"], f"unexpected tna dump: {tnas!r}"

    pnw = gfx.recv_event()
    pnw_parts = pnw.split()
    assert len(pnw_parts) == 7 and pnw_parts[0] == "pnw", f"bad pnw: {pnw!r}"
    assert pnw_parts[1].startswith("#"), f"pnw id missing #: {pnw!r}"
    p1_id = int(pnw_parts[1][1:])
    p1_x, p1_y, p1_o, p1_lvl = map(int, pnw_parts[2:6])
    assert 1 <= p1_o <= 4, f"RFC orientation must be 1..4, got {p1_o}"
    assert p1_lvl == 1 and pnw_parts[6] == "team1"

    enw = gfx.recv_event()
    enw_parts = enw.split()
    assert len(enw_parts) == 5 and enw_parts[0] == "enw", f"bad enw: {enw!r}"
    assert enw_parts[1].startswith("#") and enw_parts[2] == f"#{p1_id}", f"bad enw ids: {enw!r}"
    assert int(enw_parts[3]) == p1_x and int(enw_parts[4]) == p1_y

    # 3. Test GFX -> server queries & error codes (suc / sbp)
    gfx.send_line("msz")
    assert gfx.recv_event() == "msz 10 10"

    gfx.send_line("bct 0 0")
    b00 = gfx.recv_bct_for(0, 0).split()
    assert len(b00) == 10 and b00[:3] == ["bct", "0", "0"]

    gfx.send_line("mct")
    mct_tiles = gfx.recv_bct_tiles(100)
    assert len(mct_tiles) == 100

    gfx.send_line("tna")
    assert [gfx.recv_event(), gfx.recv_event()] == ["tna team1", "tna team2"]

    gfx.send_line(f"ppo #{p1_id}")
    assert gfx.recv_event() == f"ppo #{p1_id} {p1_x} {p1_y} {p1_o}"

    gfx.send_line(f"plv #{p1_id}")
    assert gfx.recv_event() == f"plv #{p1_id} 1"

    gfx.send_line(f"pin #{p1_id}")
    pin_parts = gfx.recv_event().split()
    assert len(pin_parts) == 11 and pin_parts[:4] == ["pin", f"#{p1_id}", str(p1_x), str(p1_y)]

    gfx.send_line("sgt")
    assert gfx.recv_event() == "sgt 100"

    gfx.send_line("sst 120")
    assert gfx.recv_event() == "sst 120"
    gfx.send_line("sgt")
    assert gfx.recv_event() == "sgt 120"
    gfx.send_line("sst 100")
    assert gfx.recv_event() == "sst 100"

    # Bad commands / bad parameters
    gfx.send_line("unknown_gfx_cmd")
    assert gfx.recv_event() == "suc"

    for bad_param_cmd in ("bct 99 99", "bct -1 0", "bct 0", "ppo #999999", "ppo 1", "plv bad", "pin #0", "sst 0", "sst -5", "sst abc"):
        gfx.send_line(bad_param_cmd)
        reply = gfx.recv_event()
        assert reply == "sbp", f"expected 'sbp' for {bad_param_cmd!r}, got {reply!r}"

    # 4. Test ppo pushes on droite, gauche, avance
    p1.send_line("droite")
    assert p1.recv_line() == "ok"
    exp_o = (p1_o % 4) + 1
    assert gfx.recv_event() == f"ppo #{p1_id} {p1_x} {p1_y} {exp_o}"
    p1_o = exp_o

    p1.send_line("gauche")
    assert p1.recv_line() == "ok"
    exp_o = ((p1_o - 2) % 4) + 1
    assert gfx.recv_event() == f"ppo #{p1_id} {p1_x} {p1_y} {exp_o}"
    p1_o = exp_o

    p1.send_line("avance")
    assert p1.recv_line() == "ok"
    exp_x, exp_y = move_torus(p1_x, p1_y, p1_o)
    assert gfx.recv_event() == f"ppo #{p1_id} {exp_x} {exp_y} {p1_o}"
    p1_x, p1_y = exp_x, exp_y

    # Verify WSS JSON observer still got JSON response notifications without breaking
    wss_msg = wss_obs.recv_json()
    assert isinstance(wss_msg, dict)

    # 5. Test ppo push on expulse victim: connect p2, walk p2 onto p1's tile, then p1 expulses p2
    p2 = ai_connect("team2")
    gfx.drain_lines(0.05)  # ignore any future S7b pnw if added later

    # Query p2's id and coordinates via p2 id = p1_id + 1 or scan ppo
    p2_id = None
    for cand in range(p1_id + 1, p1_id + 10):
        gfx.send_line(f"ppo #{cand}")
        resp = gfx.recv_event()
        if resp.startswith("ppo #"):
            _, _, sx, sy, so = resp.split()
            p2_id = cand
            p2_x, p2_y, p2_o = int(sx), int(sy), int(so)
            break
    assert p2_id is not None, "Failed to locate p2 via ppo query"

    # Steer p2 to (p1_x, p1_y)
    # Turn p2 East (2)
    while p2_o != 2:
        p2.send_line("droite")
        assert p2.recv_line() == "ok"
        assert gfx.recv_event().startswith(f"ppo #{p2_id} ")
        p2_o = (p2_o % 4) + 1
    while p2_x != p1_x:
        p2.send_line("avance")
        assert p2.recv_line() == "ok"
        assert gfx.recv_event().startswith(f"ppo #{p2_id} ")
        p2_x = (p2_x + 1) % 10
    # Turn p2 South (3)
    while p2_o != 3:
        p2.send_line("droite")
        assert p2.recv_line() == "ok"
        assert gfx.recv_event().startswith(f"ppo #{p2_id} ")
        p2_o = (p2_o % 4) + 1
    while p2_y != p1_y:
        p2.send_line("avance")
        assert p2.recv_line() == "ok"
        assert gfx.recv_event().startswith(f"ppo #{p2_id} ")
        p2_y = (p2_y + 1) % 10

    # Now p1 and p2 are on the same tile; p1 expulses p2 in direction p1_o
    p1.send_line("expulse")
    assert p1.recv_line() == "ok"
    dep = p2.recv_line()
    assert dep.startswith("deplacement"), f"expected deplacement on p2, got {dep!r}"

    pushed_x, pushed_y = move_torus(p1_x, p1_y, p1_o)
    lines = gfx.drain_lines(0.25)
    expected_ppo = f"ppo #{p2_id} {pushed_x} {pushed_y} {p2_o}"
    assert expected_ppo in lines, f"expected {expected_ppo!r} in gfx lines {lines!r}"

    p2.close()
    p1.close()
    gfx.close()
    wss_obs.close()
    print("gfx_handshake_ppo_test.py: OK")


if __name__ == "__main__":
    main()
