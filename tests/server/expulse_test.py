#!/usr/bin/env python3
"""Expulse regression. 8 players walk to tile (0,0); one pushes east."""
from pathlib import Path
import random, sys, time

sys.path.insert(0, str(Path(__file__).resolve().parent))
from obs_test import connect, send, recv

N, SIZE = 8, 10
DIRS = ["N", "E", "S", "W"]


def login_player():
    s = connect()
    recv(s)
    send(s, {"type": "login", "key": "SOME_KEY", "role": "player", "team-name": "team1"})
    s.settimeout(3)
    msgs = []
    for _ in range(5):
        msgs.append(recv(s))
        if isinstance(msgs[-1], dict) and msgs[-1].get("type") == "welcome":
            break
    w = next(m for m in msgs if isinstance(m, dict) and m.get("type") == "welcome")
    return {"s": s, "x": w["x"], "y": w["y"], "o": w["orientation"], "extra": []}


def do(p, cmd, arg=None):
    msg = {"type": "cmd", "cmd": cmd}
    if arg is not None:
        msg["arg"] = arg
    send(p["s"], msg)
    p["s"].settimeout(10)
    while True:
        m = recv(p["s"])
        if m.get("type") == "response" and m.get("cmd") == cmd:
            return m
        p["extra"].append(m)


def face(p, d):
    diff = (d - p["o"]) % 4
    for c in {0: [], 1: ["droite"], 2: ["droite", "droite"], 3: ["gauche"]}[diff]:
        do(p, c)
    p["o"] = d


if __name__ == "__main__":
    players = [login_player() for _ in range(N)]
    for p in players:
        face(p, 1)
        for _ in range((SIZE - p["x"]) % SIZE):
            do(p, "avance")
        p["x"] = 0
        face(p, 2)
        for _ in range((SIZE - p["y"]) % SIZE):
            do(p, "avance")
        p["y"] = 0

    random.seed(7)
    for p in players[1:]:
        face(p, random.randrange(4))
    pusher = players[0]
    face(pusher, 1)

    for p in players:
        p["extra"].clear()
    r = do(pusher, "expulse")
    assert r.get("status") == "ok", r
    time.sleep(1.5)

    REL_K = {0: "1", 1: "7", 2: "5", 3: "3"}
    ok_all = True
    got = 0
    for i, p in enumerate(players[1:], 1):
        p["s"].settimeout(0.5)
        try:
            while True:
                p["extra"].append(recv(p["s"]))
        except Exception:
            pass
        dep = [m for m in p["extra"] if m.get("cmd") == "deplacement"]
        expected = REL_K[(3 - p["o"]) % 4]
        st = dep[0].get("status") if dep else None
        good = bool(dep) and st == expected
        ok_all &= good
        got += bool(dep)
        print("victim %d facing %s: deplacement K=%s expected=%s %s" % (i, DIRS[p["o"]], st, expected, "OK" if good else "FAIL"))
    for p in players:
        p["s"].close()
    print("victims notified: %d/%d" % (got, N - 1))
    print("RESULT:", "PASS" if ok_all else "FAIL")
    sys.exit(0 if ok_all else 1)
