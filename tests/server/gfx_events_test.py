#!/usr/bin/env python3
"""S7b integration test: RFC 4242 server-to-gfx lifecycle events."""
import os
import socket
import time

PLAIN_PORT = int(os.environ.get("ZAPPY_PLAIN_PORT", "18675"))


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
                raise ConnectionError("EOF")
            self.buf += chunk
        line, self.buf = self.buf.split(b"\n", 1)
        text = line.decode("ascii")
        assert not text.lstrip().startswith("{"), f"JSON leaked onto plain line stream: {text!r}"
        return text

    def send_line(self, text):
        self.sock.sendall((text + "\n").encode("ascii"))

    def drain_until(self, predicate, timeout=3.0):
        seen = []
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            rem = deadline - time.monotonic()
            if rem <= 0:
                break
            line = self.recv_line(timeout=rem)
            seen.append(line)
            if predicate(line):
                return seen
        raise AssertionError(f"Did not observe expected line; seen={seen!r}")

    def drain_until_seen(self, done, timeout=3.0):
        """Collect lines until done(seen_so_far) is true.

        With SPAWN_MORE_RESOURCES=y (the shipped default) the server also pushes `bct` lines
        whenever resources respawn, at any moment, so "the first bct" is not a reliable marker
        for "the bct that follows my command". Wait for the events themselves instead."""
        seen = []
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            seen.append(self.recv_line(timeout=max(0.01, deadline - time.monotonic())))
            if done(seen):
                return seen
        raise AssertionError(f"Did not observe expected lines; seen={seen!r}")

    def close(self):
        try:
            self.sock.close()
        except Exception:
            pass


def ai_connect(team="team1"):
    c = LineConn()
    assert c.recv_line() == "BIENVENUE"
    c.send_line(team)
    int(c.recv_line())
    c.recv_line()
    return c


def main():
    gfx = LineConn()
    assert gfx.recv_line() == "BIENVENUE"
    gfx.send_line("GRAPHIC")
    assert gfx.recv_line() == "msz 10 10"
    assert gfx.recv_line() == "sgt 100"
    # The dump is every tile once, then the teams. A respawn push may add extra bct lines.
    tiles = set()
    line = gfx.recv_line()
    while line.startswith("bct "):
        tiles.add(tuple(line.split()[1:3]))
        line = gfx.recv_line()
    assert len(tiles) == 100, f"expected 100 distinct tiles in the dump, got {len(tiles)}"
    assert [line, gfx.recv_line()] == ["tna team1", "tna team2"]

    # 1. AI connect -> pnw
    p1 = ai_connect("team1")
    lines = gfx.drain_until(lambda l: l.startswith("pnw #"))
    pnw = lines[-1].split()
    p1_id = int(pnw[1][1:])
    assert pnw[6] == "team1"

    # 2. Broadcast -> pbc
    p1.send_line("broadcast hello world")
    assert p1.recv_line().startswith("message ")
    assert p1.recv_line() == "ok"
    gfx.drain_until(lambda l: l == f"pbc #{p1_id} hello world")

    # 3. Pose & Prend -> pdr/pgt + pin + bct
    def drop_or_take_done(event):
        """pdr/pgt, then pin, then a bct for the tile, in that order (a respawn bct may come earlier)."""
        def done(seen):
            if event not in seen:
                return False
            after = seen[seen.index(event) + 1:]
            pins = [i for i, l in enumerate(after) if l.startswith(f"pin #{p1_id} ")]
            return bool(pins) and any(l.startswith("bct ") for l in after[pins[0] + 1:])
        return done

    p1.send_line("pose nourriture")
    assert p1.recv_line() == "ok"
    seen = gfx.drain_until_seen(drop_or_take_done(f"pdr #{p1_id} 0"))
    assert any(l == f"pdr #{p1_id} 0" for l in seen), f"missing pdr in {seen}"
    assert any(l.startswith(f"pin #{p1_id} ") for l in seen), f"missing pin in {seen}"

    p1.send_line("prend nourriture")
    assert p1.recv_line() == "ok"
    seen = gfx.drain_until_seen(drop_or_take_done(f"pgt #{p1_id} 0"))
    assert any(l == f"pgt #{p1_id} 0" for l in seen), f"missing pgt in {seen}"
    assert any(l.startswith(f"pin #{p1_id} ") for l in seen), f"missing pin in {seen}"

    # 4. Fork -> pfk + enw
    p1.send_line("fork")
    assert p1.recv_line() == "ok"
    seen = gfx.drain_until(lambda l: l.startswith("enw #"))
    assert any(l == f"pfk #{p1_id}" for l in seen), f"missing pfk in {seen}"

    # 5. Disconnect -> pdi
    p1.close()
    gfx.drain_until(lambda l: l == f"pdi #{p1_id}", timeout=3.0)

    gfx.close()
    print("gfx_events_test.py: OK")


if __name__ == "__main__":
    main()
