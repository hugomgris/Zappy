#!/usr/bin/env python3
"""Actual-client TCP tests for displacement routing and deferred HERE.
Run after make all from client/: python3 tests/regression/displacement_socket_test.py
"""
import contextlib
import os
from pathlib import Path
import socket
import subprocess
import tempfile

BINARY = Path(os.environ.get("ZAPPY_CLIENT_BIN", str(Path(__file__).resolve().parents[2] / "client")))
INVENTORY = b"{nourriture 30, linemate 0, deraumere 0, sibur 0, mendiane 0, phiras 0, thystame 0}\n"

@contextlib.contextmanager
def client_peer():
    with socket.socket() as listener, tempfile.TemporaryFile(mode="w+") as log:
        listener.bind(("127.0.0.1", 0)); listener.listen(1); listener.settimeout(5)
        env = dict(os.environ); env.pop("ZAPPY_EASY_ASCENSION", None)
        process = subprocess.Popen([str(BINARY), "-n", "T", "-p", str(listener.getsockname()[1]),
                                    "-h", "127.0.0.1", "--no-fork", "--debug"],
                                   stdout=log, stderr=log, env=env)
        try:
            peer, _ = listener.accept()
            with peer:
                peer.settimeout(5)
                with peer.makefile("rb") as stream:
                    peer.sendall(b"BIENVENUE\n")
                    expect(stream, b"T\n"); peer.sendall(b"4\n10 10\n")
                    yield peer, stream, log
                    peer.sendall(b"mort\n")
            process.wait(timeout=5)
            log.seek(0); output=log.read()
            assert "reply does not match FIFO head" not in output, output
            assert "Player died!" in output, output
        except BaseException:
            log.seek(0); print(log.read()); raise
        finally:
            if process.poll() is None: process.kill(); process.wait(timeout=5)

def expect(stream, expected):
    line=stream.readline()
    assert line == expected, f"expected {expected!r}, got {line!r}"

def quiet(peer):
    # MSG_PEEK avoids corrupting the buffered stream if this negative check fails.
    peer.settimeout(0.2)
    try:
        data=peer.recv(1, socket.MSG_PEEK)
        raise AssertionError(f"premature command or close: {data!r}")
    except TimeoutError:
        pass
    finally:
        peer.settimeout(5)

def displacement_route():
    with client_peer() as (peer, stream, log):
        expect(stream,b"voir\n")
        peer.sendall(b"deplacement 1\n"); quiet(peer)
        # This old response must not become current vision.
        peer.sendall(b"{player linemate, , , }\n")
        expect(stream,b"voir\n"); peer.sendall(b"{player, , , }\n")
        expect(stream,b"inventaire\n"); peer.sendall(INVENTORY)
        expect(stream,b"droite\n"); expect(stream,b"avance\n")
        # Legacy spelling remains accepted. The old turn still owns its reply.
        peer.sendall(b"deplacement: 7\n"); quiet(peer)
        peer.sendall(b"ok\nok\n")
        expect(stream,b"voir\n"); peer.sendall(b"{player, , , }\n")
        expect(stream,b"inventaire\n")
        log.seek(0); output=log.read()
        assert "at x=0, y=1" in output, output
    print("PASS displacement routes through Agent, drains old vision/turn and refreshes")

def arrival_waits_for_old_move():
    with client_peer() as (peer, stream, _):
        expect(stream,b"voir\n"); peer.sendall(b"{player, , nourriture, }\n")
        expect(stream,b"inventaire\n"); peer.sendall(INVENTORY.replace(b"nourriture 30", b"nourriture 4"))
        expect(stream,b"avance\n")
        peer.sendall(b"message 0,RALLY:T:1:123\n"); quiet(peer)
        # The outstanding move executes AFTER hearing the same-tile RALLY.
        peer.sendall(b"ok\n")
        expect(stream,b"voir\n"); peer.sendall(b"{player, , , }\n")
        expect(stream,b"inventaire\n"); peer.sendall(INVENTORY)
        quiet(peer)  # No obsolete HERE and no exploration using the stale bearing.
        peer.sendall(b"message 0,RALLY:T:1:123\n")
        # Entering Rallying requests one fresh vision before HERE.
        expect(stream,b"voir\n"); peer.sendall(b"{player, , , }\n")
        expect(stream,b"broadcast HERE:T:1\n"); peer.sendall(b"ok\n")
    print("PASS HERE waits for the old move and requires a fresh same-tile bearing")

if __name__ == "__main__":
    displacement_route(); arrival_waits_for_old_move()
    print("2 displacement/rally real-socket scenarios passed")
