#!/usr/bin/env python3
"""Verify S5a scheduler rules over a live socket:
1. Send N 'avance' back to back; N commands take ~N*7/t s (delays chained).
2. Unknown command receives an immediate 'ko' response.
3. Per-client queue caps at 10: commands 11 and 12 in a burst are dropped."""
from pathlib import Path
import sys, time

sys.path.insert(0, str(Path(__file__).resolve().parent))
from obs_test import connect, send, recv

T = float(sys.argv[1])
N = int(sys.argv[2])
expected = N * 7.0 / T

s = connect()
recv(s)
send(s, {"type": "login", "key": "SOME_KEY", "role": "player", "team-name": "team1"})
s.settimeout(5)
while True:
    m = recv(s)
    if isinstance(m, dict) and m.get("type") == "welcome":
        break

# 1. Chained command delays
t0 = time.time()
for _ in range(N):
    send(s, {"type": "cmd", "cmd": "avance"})
got = 0
while got < N:
    m = recv(s)
    if m.get("type") == "response" and m.get("cmd") == "avance":
        got += 1
        print("  answer %d at %.2f s" % (got, time.time() - t0))
elapsed = time.time() - t0
print("t=%g N=%d  expected sequential ~%.2f s, measured %.2f s" % (T, N, expected, elapsed))
if elapsed < expected * 0.85:
    print("FAIL: commands completed too fast (delays not chained)")
    sys.exit(1)

# 2. Unknown command -> immediate ko
send(s, {"type": "cmd", "cmd": "bogus_cmd"})
m = recv(s)
if not (isinstance(m, dict) and m.get("type") == "response"
        and m.get("cmd") == "bogus_cmd" and m.get("status") == "ko"):
    print("FAIL: expected ko for unknown command, got:", m)
    sys.exit(1)
print("  unknown command -> ko: OK")

# 3. 10-command queue cap (commands 11 & 12 with args must be dropped cleanly)
for _ in range(10):
    send(s, {"type": "cmd", "cmd": "avance"})
send(s, {"type": "cmd", "cmd": "prend", "arg": "linemate"})
send(s, {"type": "cmd", "cmd": "broadcast", "arg": "should_be_dropped"})

got_cap = 0
while got_cap < 10:
    m = recv(s)
    if m.get("type") == "response":
        if m.get("cmd") != "avance":
            print("FAIL: unexpected response while draining 10-cmd burst:", m)
            sys.exit(1)
        got_cap += 1

# Queue is now empty: a sentinel 'inventaire' must be the very next response
send(s, {"type": "cmd", "cmd": "inventaire"})
while True:
    m = recv(s)
    if isinstance(m, dict) and m.get("type") == "response":
        if m.get("cmd") != "inventaire":
            print("FAIL: 11th/12th command was not dropped! Got:", m)
            sys.exit(1)
        break
print("  10-command cap (11th & 12th dropped): OK")

s.close()
print("PASS")
