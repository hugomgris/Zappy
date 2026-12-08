#!/usr/bin/env python3
"""No active wait, and no early commands after an idle spell (S4).

1. An idle server (one player, nothing due for a long time) must use almost no CPU: select() sleeps
   until the next deadline instead of waking 1000 times a second.
2. Sleeping in select() must not make the game clock stale: a command that arrives after a long
   idle spell is still scheduled `delay` time units from NOW, not from when the server last woke up.
   With t=100 'avance' takes 7 units = 70 ms; if it answers in under ~50 ms the command ran early.
Needs ZAPPY_SERVER_PID (set by run_tests.sh) to read the server's CPU time from /proc."""
import json, os, sys, time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from obs_test import connect, send, recv

PID = int(os.environ["ZAPPY_SERVER_PID"])
HZ = os.sysconf("SC_CLK_TCK")


def cpu_ticks():
    with open("/proc/%d/stat" % PID) as f:
        fields = f.read().rsplit(")", 1)[1].split()
    return int(fields[11]) + int(fields[12])        # utime + stime


def login_player(team="team1"):
    s = connect()
    recv(s)
    send(s, {"type": "login", "key": "SOME_KEY", "role": "player", "team-name": team})
    s.settimeout(5)
    for _ in range(5):
        m = recv(s)
        if isinstance(m, dict) and m.get("type") == "welcome":
            return s
    raise AssertionError("no welcome message")


def timed(player, cmd):
    send(player, {"type": "cmd", "cmd": cmd})
    t0 = time.time()
    player.settimeout(5)
    while True:
        m = recv(player)
        if isinstance(m, dict) and m.get("cmd") == cmd:
            return time.time() - t0


p = login_player()
time.sleep(0.5)

# --- 1: CPU while idle ---------------------------------------------------------------------
WINDOW = 4.0
before = cpu_ticks()
time.sleep(WINDOW)
used = (cpu_ticks() - before) / HZ
pct = 100.0 * used / WINDOW
print("idle server CPU: %.3fs over %.0fs (%.2f%%)" % (used, WINDOW, pct))
assert pct < 1.0, "the idle server burns %.2f%% CPU: it is still polling instead of sleeping" % pct

# --- 2: a command after the idle spell takes its full delay ----------------------------------
took = timed(p, "avance")
print("avance after %.0fs idle answered in %.0f ms (expected about 70 ms)" % (WINDOW, took * 1000))
assert took > 0.05, ("avance answered in %.0f ms after an idle spell: it was scheduled from a stale "
                     "clock and ran early" % (took * 1000))
print("RESULT: PASS")
