#!/usr/bin/env python3
"""Exercise the actual client executable against a local deterministic TCP peer.
Run after make: python3 tests/regression/delayed_reply_test.py
"""
import os
from pathlib import Path
import socket
import subprocess
import tempfile
import time

binary = Path(os.environ.get("ZAPPY_CLIENT_BIN", str(Path(__file__).resolve().parents[2] / "client")))


def scenario(disconnect):
    with socket.socket() as listener, tempfile.TemporaryFile(mode="w+") as log:
        listener.bind(("127.0.0.1", 0))
        listener.listen(1)
        listener.settimeout(5)
        env = dict(os.environ)
        env.pop("ZAPPY_EASY_ASCENSION", None)
        process = subprocess.Popen([str(binary), "-n", "T", "-p", str(listener.getsockname()[1]),
                                    "-h", "127.0.0.1", "--no-fork", "--debug"],
                                   stdout=log, stderr=log, env=env)
        try:
            peer, _ = listener.accept()
            with peer:
                peer.settimeout(5)
                stream = peer.makefile("rb")
                peer.sendall(b"BIENVENUE\n")
                assert stream.readline() == b"T\n"
                peer.sendall(b"4\n10 10\n")
                assert stream.readline() == b"voir\n"
                # Beyond the removed 3000 ms cutoff. There must be no retry or
                # new command while the peer still owes this one response.
                peer.settimeout(3.4)
                try:
                    data = peer.recv(1)
                    raise AssertionError(f"premature command or close: {data!r}")
                except TimeoutError:
                    pass
                peer.settimeout(5)
                peer.sendall(b"{player, , , }\n")
                assert stream.readline() == b"inventaire\n"
                peer.sendall(b"{nourriture 20, linemate 0, deraumere 0, sibur 0, mendiane 0, phiras 0, thystame 0}\n")
                # Participant notification must not steal the next response.
                next_command = stream.readline()
                assert next_command
                if disconnect:
                    stream.close()
                    peer.shutdown(socket.SHUT_RDWR)
                else:
                    peer.sendall(b"elevation en cours\n")
                    time.sleep(0.15)
                    assert process.poll() is None
                    peer.sendall(b"mort\n")
                    stream.close()
            process.wait(timeout=5)
            log.seek(0)
            output = log.read()
            assert "timeout on" not in output, output
            assert "Refreshed vision" in output, output
            assert "Refreshed inventory" in output, output
            assert "Reconnected" not in output, output
            assert "reply does not match FIFO head" not in output, output
            print("PASS delayed reply + " + ("disconnect stops agent" if disconnect else "participant notification + death"))
        finally:
            if process.poll() is None:
                process.kill()
                process.wait(timeout=5)


scenario(False)
scenario(True)
print("2 real-socket scenarios passed")
