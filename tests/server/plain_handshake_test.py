#!/usr/bin/env python3
"""S5e raw-socket handshake test for the mandatory plain-text AI port (-p)."""
import os
import socket
import sys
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


def open_plain():
    s = socket.create_connection((HOST, PORT), timeout=3.0)
    line, buf = recv_line(s, b"")
    assert line == "BIENVENUE", f"expected BIENVENUE, got {line!r}"
    return s, buf


def test_valid_team_and_split_line():
    s, buf = open_plain()
    # Send team name split across two TCP writes to verify line_buf framing
    s.sendall(b"tea")
    time.sleep(0.05)
    s.sendall(b"m1\n")

    nb_line, buf = recv_line(s, buf)
    dim_line, buf = recv_line(s, buf)
    assert nb_line is not None and nb_line.isdigit(), f"bad remaining line: {nb_line!r}"
    assert dim_line == "10 10", f"expected '10 10', got {dim_line!r}"
    print(f"  valid team (split write) -> nb={nb_line}, dims={dim_line}: OK")
    return s


def test_unknown_team_gets_ko_and_close():
    s, buf = open_plain()
    s.sendall(b"no_such_team\n")
    reply, buf = recv_line(s, buf)
    assert reply == "ko", f"expected 'ko' for unknown team, got {reply!r}"
    # Server must close the connection after ko
    s.settimeout(2.0)
    tail = s.recv(64)
    assert tail == b"", f"expected EOF after ko, got {tail!r}"
    s.close()
    print("  unknown team -> ko + close: OK")


def test_full_team_gets_ko_and_close():
    # team2 has 10 slots (total -c 20 across 2 teams); fill all slots, then check 11th
    held = []
    try:
        for _ in range(10):
            s, buf = open_plain()
            s.sendall(b"team2\n")
            nb_line, buf = recv_line(s, buf)
            dim_line, buf = recv_line(s, buf)
            assert nb_line is not None and nb_line.isdigit(), f"expected slot count, got {nb_line!r}"
            assert dim_line == "10 10", f"expected '10 10', got {dim_line!r}"
            held.append(s)

        s_over, buf = open_plain()
        s_over.sendall(b"team2\n")
        reply, buf = recv_line(s_over, buf)
        assert reply == "ko", f"expected 'ko' when team is full, got {reply!r}"
        s_over.settimeout(2.0)
        tail = s_over.recv(64)
        assert tail == b"", f"expected EOF after ko on full team, got {tail!r}"
        s_over.close()
        print("  full team -> ko + close: OK")
    finally:
        for s in held:
            s.close()


def main():
    s1 = test_valid_team_and_split_line()
    try:
        test_unknown_team_gets_ko_and_close()
        test_full_team_gets_ko_and_close()
    finally:
        s1.close()
    print("RESULT: PASS")


if __name__ == "__main__":
    main()
