#!/usr/bin/env python3
"""Verify S5b server behavior over a live socket:
1. CLI -t overrides config TIME_UNIT.
2. prend/pose do not emit 'Tile contents' spam to server stdout."""
from pathlib import Path
import os, socket, subprocess, sys, tempfile, time

sys.path.insert(0, str(Path(__file__).resolve().parent))
from obs_test import connect, send, recv, login, snapshot_tick

SERVER_DIR = Path(__file__).resolve().parents[2] / "server"
SERVER_BIN = SERVER_DIR / "zappy"
PORT = int(os.environ.get("ZAPPY_TEST_PORT", "18674"))

with tempfile.TemporaryDirectory(prefix="zappy_s5b_") as tmpdir:
    tmp = Path(tmpdir)
    (tmp / "config").write_text(
        "INITIAL_LIFE_UNITS = 10\n"
        "LIFE_UNIT_TO_TIME = 126\n"
        "NUMBER_OF_CLIENTS = 20\n"
        "TIME_UNIT = 100\n"
        "SPAWN_MORE_RESOURCES = 0\n"
        "LOG_LEVEL = 3\n"
        "LOG_FILE_PATH = test.log\n"
        "LOG_ERASE = 1\n",
        encoding="utf-8",
    )
    certs_src = SERVER_DIR / "certs"
    if certs_src.exists():
        (tmp / "certs").symlink_to(certs_src, target_is_directory=True)

    stdout_log = tmp / "stdout.txt"
    with stdout_log.open("w", encoding="utf-8") as out_fp:
        proc = subprocess.Popen(
            [str(SERVER_BIN), "-p", str(PORT + 1), "--wss-port", str(PORT), "-x", "10", "-y", "10", "-n", "team1", "-t", "25"],
            cwd=str(tmp),
            stdout=out_fp,
            stderr=subprocess.STDOUT,
        )
        try:
            # Wait for port to listen (bail early if server dies)
            deadline = time.time() + 5.0
            connected = False
            while time.time() < deadline:
                if proc.poll() is not None:
                    break
                try:
                    with socket.create_connection(("127.0.0.1", PORT), timeout=0.2):
                        connected = True
                        break
                except OSError:
                    time.sleep(0.05)

            if not connected:
                out_fp.flush()
                print("FAIL: server exited or did not listen. Output:\n" + stdout_log.read_text(errors="replace"))
                sys.exit(1)

            # Start clock via SIGUSR1
            proc.send_signal(10)

            # Observer checks t == 25 (CLI -t 25 beat config TIME_UNIT=100)
            obs, msgs = login()
            obs.close()
            t_val, _ = snapshot_tick(msgs)
            if t_val != 25:
                print("FAIL: expected snapshot tick=25 (CLI > config), got:", t_val, msgs)
                sys.exit(1)
            print("  CLI -t 25 over config TIME_UNIT=100: OK")

            # Player runs pose + prend and must not produce 'Tile contents' on stdout
            p = connect()
            recv(p)
            send(p, {"type": "login", "key": "SOME_KEY", "role": "player", "team-name": "team1"})
            p.settimeout(5)
            while True:
                m = recv(p)
                if isinstance(m, dict) and m.get("type") == "welcome":
                    break

            send(p, {"type": "cmd", "cmd": "pose", "arg": "nourriture"})
            while True:
                m = recv(p)
                if isinstance(m, dict) and m.get("type") == "response" and m.get("cmd") == "pose":
                    break

            send(p, {"type": "cmd", "cmd": "prend", "arg": "nourriture"})
            while True:
                m = recv(p)
                if isinstance(m, dict) and m.get("type") == "response" and m.get("cmd") == "prend":
                    break
            p.close()
        finally:
            if proc.poll() is None:
                proc.terminate()
                proc.wait(timeout=5)

    out_text = stdout_log.read_text(encoding="utf-8", errors="replace")
    if "Tile contents" in out_text:
        print("FAIL: m_print_tile printed to stdout:\n" + out_text)
        sys.exit(1)
    print("  zero 'Tile contents' stdout spam on pose/prend: OK")

print("PASS")
