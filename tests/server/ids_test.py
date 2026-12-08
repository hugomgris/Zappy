#!/usr/bin/env python3
"""Player ids end to end (S2). The GUI keys everything on `player_id`, so:
  1. the id in the observer's snapshot must be the id in the live events of that same player;
  2. ids are small monotonic numbers (1, 2, ...), not socket fds;
  3. a player born from an egg keeps the id it had when the egg hatched, after being claimed.
Needs the server started and its clock running (run_tests.sh does both)."""
import json, sys, time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from obs_test import connect, send, recv, login as login_observer


def login_player(team="team1"):
    s = connect()
    recv(s)                                    # bienvenue
    send(s, {"type": "login", "key": "SOME_KEY", "role": "player", "team-name": team})
    s.settimeout(5)
    for _ in range(5):
        m = recv(s)
        if isinstance(m, dict) and m.get("type") == "welcome":
            return s
    raise AssertionError("no welcome message from the server")


def do(player, observer, cmd):
    """Send `cmd` as `player`; return the player_id the OBSERVER saw on the mirrored response."""
    send(player, {"type": "cmd", "cmd": cmd})
    observer.settimeout(10)
    deadline = time.time() + 10
    while time.time() < deadline:
        m = recv(observer)
        if isinstance(m, dict) and m.get("type") == "response" and m.get("cmd") == cmd:
            return m.get("player_id")
    raise AssertionError("the observer never saw the response to '%s'" % cmd)


# --- 1 and 2: snapshot id == event id, and the id is not an fd -----------------------------
a = login_player()
obs, msgs = login_observer()
snap = next(m for m in msgs if isinstance(m, dict) and "players" in m)
ids = sorted(p["id"] for p in snap["players"])
print("snapshot player ids:", ids)
assert ids == [1], "the first player on a fresh server must have id 1, got %s" % ids

seen = do(a, obs, "avance")
print("observer saw player_id=%s for player A's 'avance'" % seen)
assert seen == 1, "event player_id %s differs from the snapshot id 1" % seen

# --- 3: egg hatch + claim keeps the id -------------------------------------------------------
send(a, {"type": "cmd", "cmd": "fork"})
print("A forked; waiting for the egg to hatch (42 + 600 time units at t=100 is about 6.4 s)...")
time.sleep(8)
b = login_player()                              # claims the hatched egg
seen_b = do(b, obs, "avance")
print("observer saw player_id=%s for the claimed player B" % seen_b)
assert seen_b == 2, "the claimed egg player must keep id 2 (the id it got when it hatched), got %s" % seen_b

# A is unaffected
assert do(a, obs, "droite") == 1, "player A's id changed"
print("RESULT: PASS")
