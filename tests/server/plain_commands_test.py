#!/usr/bin/env python3
"""S5f integration test: plain-text AI protocol commands over -p."""
import os
import re
import socket
import time

HOST = "127.0.0.1"
PORT = int(os.environ.get("ZAPPY_PLAIN_PORT", "18675"))


def recv_line(sock, buf, timeout=3.0):
    sock.settimeout(timeout)
    while b"\n" not in buf:
        chunk = sock.recv(4096)
        if not chunk:
            return None, buf
        buf += chunk
    line, buf = buf.split(b"\n", 1)
    return line.decode("utf-8", errors="replace").rstrip("\r"), buf


def connect_player(team="team1"):
    s = socket.create_connection((HOST, PORT), timeout=3.0)
    buf = b""
    line, buf = recv_line(s, buf)
    assert line == "BIENVENUE", f"expected BIENVENUE, got {line!r}"
    s.sendall(f"{team}\n".encode())
    nb, buf = recv_line(s, buf)
    dims, buf = recv_line(s, buf)
    assert nb is not None and nb.isdigit(), f"expected slot count, got {nb!r}"
    assert dims == "10 10", f"expected '10 10', got {dims!r}"
    return s, buf


def main():
    p1, b1 = connect_player("team1")
    p2, b2 = connect_player("team2")
    try:
        # 1. Basic movement & turns
        for cmd in ("avance", "droite", "gauche"):
            p1.sendall(f"{cmd}\n".encode())
            r, b1 = recv_line(p1, b1)
            assert r == "ok", f"{cmd}: expected 'ok', got {r!r}"
        print("  avance / droite / gauche -> ok: OK")

        # 2. connect_nbr
        p1.sendall(b"connect_nbr\n")
        r, b1 = recv_line(p1, b1)
        assert r is not None and r.isdigit(), f"connect_nbr: expected integer, got {r!r}"
        print(f"  connect_nbr -> {r}: OK")

        # 3. inventaire format: {nourriture N, linemate N, ...}
        p1.sendall(b"inventaire\n")
        r, b1 = recv_line(p1, b1)
        assert r is not None and r.startswith("{") and r.endswith("}"), f"inventaire: bad braces {r!r}"
        for res in ("nourriture", "linemate", "deraumere", "sibur", "mendiane", "phiras", "thystame"):
            assert re.search(rf"\b{res} \d+\b", r), f"inventaire missing '{res} N' in {r!r}"
        print(f"  inventaire -> {r}: OK")

        # 4. voir format: {tile0, tile1, tile2, tile3}
        p1.sendall(b"voir\n")
        r, b1 = recv_line(p1, b1)
        assert r is not None and r.startswith("{") and r.endswith("}"), f"voir: bad braces {r!r}"
        assert r.count(",") == 3, f"voir at level 1 should have 4 tiles (3 commas), got {r!r}"
        assert "player" in r.split(",")[0], f"voir tile 0 should contain player: {r!r}"
        print(f"  voir -> {r}: OK")

        # 5. pose & prend nourriture
        p1.sendall(b"pose nourriture\n")
        r, b1 = recv_line(p1, b1)
        assert r == "ok", f"pose nourriture: expected 'ok', got {r!r}"
        p1.sendall(b"prend nourriture\n")
        r, b1 = recv_line(p1, b1)
        assert r == "ok", f"prend nourriture: expected 'ok', got {r!r}"
        p1.sendall(b"prend bogus_item\n")
        r, b1 = recv_line(p1, b1)
        assert r == "ko", f"prend bogus_item: expected 'ko', got {r!r}"
        print("  pose / prend -> ok/ko: OK")

        # 6. broadcast (with spaces in text) -> sender gets ok, receiver gets message K,<text>
        p1.sendall(b"broadcast hello plain world\n")
        # p1 receives both its own message and ok (order: message then ok)
        r1a, b1 = recv_line(p1, b1)
        r1b, b1 = recv_line(p1, b1)
        assert {r1a, r1b} == {"ok", "message 0,hello plain world"}, f"broadcast sender got {r1a!r}, {r1b!r}"
        r2, b2 = recv_line(p2, b2)
        assert re.match(r"^message [0-8],hello plain world$", r2 or ""), f"broadcast receiver got {r2!r}"
        print(f"  broadcast -> receiver got {r2!r}: OK")

        # 7. fork -> ok
        p1.sendall(b"fork\n")
        r, b1 = recv_line(p1, b1, timeout=4.0)
        assert r == "ok", f"fork: expected 'ok', got {r!r}"
        print("  fork -> ok: OK")

        # 8. unknown commands (including removed S6a leader commands) -> ko
        for bad in ("does_not_exist", "claim_leader", "disband_leader"):
            p1.sendall(f"{bad}\n".encode())
            r, b1 = recv_line(p1, b1)
            assert r == "ko", f"{bad}: expected 'ko', got {r!r}"
        print("  unknown / removed leader commands -> ko: OK")

        # 9. split command across TCP writes
        p1.sendall(b"ava")
        time.sleep(0.05)
        p1.sendall(b"nce\n")
        r, b1 = recv_line(p1, b1)
        assert r == "ok", f"split avance: expected 'ok', got {r!r}"
        print("  split command across writes -> ok: OK")

    finally:
        p1.close()
        p2.close()

    print("RESULT: PASS")


if __name__ == "__main__":
    main()
