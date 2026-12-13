#!/usr/bin/env python3
"""Integration test: reaching victory emits seg + game_end, closes client sockets, and exits server cleanly."""
import os
import socket
import time
import obs_test

PLAIN_PORT = int(os.environ.get("ZAPPY_PLAIN_PORT", "18675"))
WSS_PORT = int(os.environ.get("ZAPPY_WSS_PORT", "18674"))
SRV_PID = int(os.environ["ZAPPY_SERVER_PID"])


def recv_until(sock, needle, timeout=5.0):
    sock.settimeout(timeout)
    buf = b""
    end = time.time() + timeout
    while needle not in buf and time.time() < end:
        chunk = sock.recv(4096)
        if not chunk:
            break
        buf += chunk
    return buf


def main():
    obs_test.PORT = WSS_PORT
    wss, init_msgs = obs_test.login()
    assert init_msgs and init_msgs[0].get("type") == "bienvenue", f"unexpected wss init: {init_msgs!r}"

    gfx = socket.create_connection(("127.0.0.1", PLAIN_PORT), timeout=3.0)
    assert recv_until(gfx, b"BIENVENUE\n") == b"BIENVENUE\n"
    gfx.sendall(b"GRAPHIC\n")
    dump = recv_until(gfx, b"tna team1\n")
    assert b"msz " in dump and b"tna team1\n" in dump

    ai = socket.create_connection(("127.0.0.1", PLAIN_PORT), timeout=3.0)
    assert recv_until(ai, b"BIENVENUE\n") == b"BIENVENUE\n"
    ai.sendall(b"team1\n")
    hs = recv_until(ai, b"10 10\n")
    assert b"10 10\n" in hs, f"unexpected AI handshake: {hs!r}"

    # ZAPPY_EASY_ASCENSION=1 requires 1 player at level 8 to win (7 incantations: 1->8)
    for _ in range(7):
        ai.sendall(b"incantation\n")

    gfx_tail = recv_until(gfx, b"seg team1\n", timeout=8.0)
    assert b"seg team1\n" in gfx_tail, f"GFX did not receive seg team1, got: {gfx_tail!r}"

    # AI client must NOT receive raw JSON game_end and must hit clean EOF
    ai.settimeout(3.0)
    ai_rest = b""
    while True:
        try:
            chunk = ai.recv(4096)
        except socket.timeout:
            raise AssertionError(f"AI socket did not close on victory (received so far: {ai_rest!r})")
        if not chunk:
            break
        ai_rest += chunk
    assert b"game_end" not in ai_rest, f"Plain-text AI received JSON game_end: {ai_rest!r}"

    # WSS observer should receive game_end before EOF
    saw_game_end = False
    wss.settimeout(1.0)
    for _ in range(20):
        try:
            msg = obs_test.recv(wss)
        except Exception:
            break
        if isinstance(msg, dict) and msg.get("type") == "game_end" and msg.get("winner_team") == "team1":
            saw_game_end = True
            break
    assert saw_game_end, "WSS observer did not receive game_end"

    # Server process must exit cleanly (not stay alive paused)
    deadline = time.time() + 3.0
    exited = False
    while time.time() < deadline:
        try:
            os.kill(SRV_PID, 0)
            time.sleep(0.05)
        except ProcessLookupError:
            exited = True
            break
    assert exited, f"Server pid {SRV_PID} remained alive after victory instead of exiting cleanly"

    ai.close()
    gfx.close()
    wss.close()
    print("win_exit_test.py: OK")


if __name__ == "__main__":
    main()
